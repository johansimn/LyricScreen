import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Aurora, ported from AuroraFX.swift: northern lights over a mountain lake. A cached plate holds
/// the night (gradient, airglow, a faint Milky Way, stars) and the lake mirroring it; a second one
/// the snowy range, forested hills and spruces with their reflections. Three folded curtains, far
/// to near, carry rays coloured by height above their lower border (green 557.7 nm border, red
/// 630 nm crown, a little blue-violet at the top, a pink fringe in surges), leaning towards the
/// album's colours. Lyrics drive the light, frame for frame as on the Mac: a sung word brightens
/// the curtain above it, draws the sheet down towards it and sends a ripple along the fold; every
/// line opens with a substorm surge. Words float above the lake, raked by the aurora's light, and
/// the water mirrors them.
class AuroraStage extends StatelessWidget {
  const AuroraStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<EffectLayout>(style: const AuroraStyle(), args: args);
}

class AuroraStyle extends FxStyle {
  const AuroraStyle();

  @override
  String get id => 'aurora';

  static const enter = 0.55, exit = 0.7;

  /// How long a sung word's light stays on the curtain, and how long a line's surge runs.
  static const wordLife = 2.4, surgeLife = 3.4;

  /// A line drifts up into the light and fades as the next one rises into place.
  static const leaveTime = 0.62;

  static double surgeStart(ELine l) => l.words.isEmpty ? l.start : l.words.first.start;

  @override
  List<EffectSpan> spans(List<ELine> lines) => [
        ...EffectTiming.standard(lines, enter: enter, wordAfter: wordLife, exit: exit),
        for (final l in lines) ...[
          EffectSpan(surgeStart(l) - 0.04, surgeStart(l) + surgeLife, 120),
          EffectSpan(l.end - enter - 0.02, l.end - enter + leaveTime, 120),
        ],
      ];

  @override
  double? get ambient => 120;

  @override
  FxOptions get options => const FxOptions(baseSize: 52, wrap: 0.72, lineSpacing: 1.3);

  static const lightBins = 64;
  static const _levelAlpha = [0.12, 0.26, 0.45, 0.68, 0.95];
  static const _rayStops = [0.0, 0.015, 0.04, 0.08, 0.14, 0.22, 0.32, 0.44, 0.58, 0.74, 0.88, 1.0];
  static const _sheetAlpha = [0.24, 0.15, 0.09, 0.055];
  static const _sheetFrac = [0.10, 0.24, 0.46, 0.80];
  static const _reflectionSmear = [(-3.5, 0.30), (-1.2, 0.55), (0.0, 1.0), (1.6, 0.55), (4.0, 0.30)];

  static _Scene _sceneOf(EffectLayout p, MacEnv env) {
    final W = p.W, H = p.H, top = env.topInset;
    final sky = math.max(H - top, 1.0);
    final wide = smoothstep(0.8, 2.4, W / sky);
    return _Scene(W, H, top, sky, p.unit, (top + sky * (0.75 - 0.05 * wide)).roundToDouble(), top + sky * (0.57 - 0.07 * wide), wide);
  }

  static List<_Curtain> _curtains(_Scene sc) {
    final w = sc.wide;
    return [
      _Curtain(0.60 - 0.02 * w, 0.20, 0.45, 7.0, 0.25, 0.03, 0.12, 0.55, 0.75, 3, 4.2),
      _Curtain(0.45 - 0.03 * w, 0.34, 0.62, 5.5, 0.38, 0.05, 0.30, 0.25, 0.85, 2, 2.1),
      _Curtain(0.34 - 0.05 * w, 0.68, 1.0, 4.2, 0.62, 0.075, 0.46, 0.0, 0.0, 1, 0),
    ];
  }

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final sc = _sceneOf(p, env);
    final W = sc.W, H = sc.H;
    final rm = env.reduceMotion;
    final tm = rm ? 0.0 : t;
    final pal = AuroraPalette(env.colors, env.album);
    final detail = env.lowPower ? 0.62 : 1.0;
    final act = _activity(p, t, sc, !rm);

    final land = _AuroraLand.make(sc, p.seed);
    final key = '${W.round()}x${H.round()}|${sc.top.round()}|${sc.shore}|${p.seed}|${env.lowPower}|${pal.key}';
    final back = _AuroraPlates.image('$key|back', () => _backPlate(sc, pal, p.seed, env.lowPower));
    final plate = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(back, Rect.fromLTWH(0, 0, back.width.toDouble(), back.height.toDouble()), Rect.fromLTWH(0, 0, W, H), plate);
    _drawTwinkles(canvas, p, sc, tm, pal, detail);

    final cs = _curtains(sc);
    final built = [for (final c in cs) _build(c, p, sc, tm, act, detail, !rm)];
    final stops = [for (final c in cs) rayStopColors(pal, c.haze)];
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, W, sc.shore));
    _drawAurora(canvas, cs, built, stops, sc, pal, act, false, 1, env.lowPower);
    canvas.restore();
    if (H > sc.shore) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, sc.shore, W, H - sc.shore));
      canvas.translate(0, 2 * sc.shore);
      canvas.scale(1, -1);
      _drawAurora(canvas, cs, built, stops, sc, pal, act, true, 0.62, env.lowPower);
      canvas.restore();
    }
    final front = _AuroraPlates.image('$key|front', () => _frontPlate(sc, land, pal));
    canvas.drawImageRect(
        front, Rect.fromLTWH(0, 0, front.width.toDouble(), front.height.toDouble()), Rect.fromLTWH(0, land.plateTop, W, H - land.plateTop), plate);
    _drawLandLight(canvas, sc, land, pal, act);
    _drawWords(canvas, p, sc, t, tm, env, pal, act, _mergedLight(built));
    _drawDust(canvas, p, sc, tm, pal, detail, act);
  }

  // MARK: Activity

  static _Activity _activity(EffectLayout p, double t, _Scene sc, bool motion) {
    final a = _Activity();
    final i = p.line(t, lead: 0.1);
    if (i < 0) return a;
    final W = sc.W;
    var sum = 0.0;
    for (var j = math.max(0, i - 2); j <= i; j++) {
      final l = p.lines[j];
      for (final w in l.words) {
        final age = t - w.start;
        if (!(age > 0 && age < wordLife)) continue;
        final cut = smoothstep(wordLife, wordLife * 0.62, age);
        final light = Attack.light(age, tau: 0.045) * math.exp(-age / 0.85) * cut;
        final lean = (1 - math.exp(-age / 0.26)) * math.exp(-age / 0.95) * cut / 0.47;
        a.pulses.add(_Pulse(W / 2 + w.x + w.width / 2, light, lean, age));
        sum += light;
      }
      final s0 = surgeStart(l);
      final age = t - s0;
      if (age > 0 && age < surgeLife) {
        final gap = j > 0 ? s0 - p.lines[j - 1].lastWordEnd : 4.0;
        final dense = l.words.where((w) => w.start < s0 + 1.6).length.toDouble();
        final strength = 0.5 + 0.32 * smoothstep(0.3, 3.0, gap) + 0.18 * smoothstep(1, 4, dense);
        final cut = smoothstep(surgeLife, surgeLife * 0.55, age);
        final s = strength * Attack.light(age, tau: 0.09) * math.exp(-age / 1.25) * cut;
        a.surge += 0.45 * s;
        if (motion) {
          var lo = double.infinity, hi = -double.infinity;
          for (final w in l.words) {
            lo = math.min(lo, W / 2 + w.x);
            hi = math.max(hi, W / 2 + w.x);
          }
          if (!lo.isFinite) lo = hi = W / 2;
          final xc = (lo + hi) / 2;
          final reach = W * 0.62 * (1 - math.exp(-age / 0.9));
          final sigma = W * (0.07 + 0.05 * age);
          a.fronts.add(_Front(xc - reach, s, sigma));
          a.fronts.add(_Front(xc + reach, s, sigma));
        }
      }
    }
    a.level = 1.5 * (1 - math.exp(-(0.55 * sum + a.surge) / 1.5));
    return a;
  }

  // MARK: Curtains

  static _Built _build(_Curtain c, EffectLayout p, _Scene sc, double t, _Activity act, double detail, bool motion) {
    final W = sc.W, u = sc.u;
    final y0 = sc.top + sc.sky * c.hem;
    final L = sc.sky * c.length;
    final ds = math.max(c.spacing * u / detail, 1.5);
    final seed = p.seed + c.salt * 0x9E3779B9;
    const modes = [(0.042, 0.62, 0.010), (0.013, 0.23, -0.026), (0.0022, 0.085, 0.05)];
    final target = sc.cy - p.lineHeight * 0.95;
    final b = _Built()
      ..bucketH = math.max(3 * u, 1.5)
      ..length = L;
    final hemTop = <Offset>[], hemBottom = <Offset>[], fringeTop = <Offset>[], fringeBottom = <Offset>[];
    final base = <Offset>[], crownLow = <Offset>[], crownHigh = <Offset>[];
    final tops = [<Offset>[], <Offset>[], <Offset>[], <Offset>[]];
    final n = math.min((1.2 * W / ds).floor(), 3000);
    final binW = W / lightBins;
    var fringeSum = 0.0;
    for (var i = 0; i < n; i++) {
      final (j1, r2, r3) = hash3(i, c.salt, 31, p.seed);
      final (_, r5, _) = hash3(i, c.salt, 37, p.seed);
      final s = -0.1 * W + (i + 0.85 * (j1 - 0.5)) * ds;
      var x = s, yh = y0;
      for (var k = 0; k < modes.length; k++) {
        final m = modes[k];
        final kappa = 2 * math.pi / (m.$2 * W);
        final th = kappa * (s - m.$3 * W * t) + c.phase * (k + 1) + c.salt * 1.3;
        x += m.$1 * W * math.sin(th);
        yh -= m.$1 * W * c.rho * math.cos(th);
      }
      final sx = s / W - 0.5;
      yh += sc.sky * c.bow * sx * sx * 4 + 4 * u * math.sin(s / W * 6.3 + t * 0.21 + c.phase);
      final persp = (1 + 1.4 * (y0 - yh) / sc.sky).clamp(0.65, 1.45);

      var swell = 0.0, lean = 0.0, ripple = 0.0;
      for (final q in act.pulses) {
        final d = s - q.x;
        final sg = (80 + 280 * q.age) * u;
        swell += q.light * math.exp(-d * d / (sg * sg));
        if (motion) {
          final sl = (85 + 120 * q.age) * u;
          lean += q.lean * math.exp(-d * d / (sl * sl));
          final f = d.abs() - 430 * u * q.age;
          final rw = (34 + 30 * q.age) * u;
          ripple += q.light * math.exp(-f * f / (rw * rw));
        }
      }
      var surge = act.surge;
      for (final f in act.fronts) {
        final d = (s - f.x) / f.sigma;
        surge += f.a * math.exp(-d * d);
      }
      if (motion) {
        yh += math.min(math.max(0.0, target - yh) * c.reach, 0.065 * sc.sky) * math.min(lean, 1.2);
        yh -= 9 * u * ripple;
        x += 5 * u * ripple * math.sin(s / (11 * u));
      }

      final patch = smoothstep(0.08, 0.92, valueNoise(s / W * 3.1 - t * 0.035 + c.salt * 7.7, seed));
      final arc = 1 - c.extent * smoothstep(0.30, 0.62, valueNoise(s / W * 1.3 + t * 0.012 + c.salt * 2.9, seed + 3));
      final pulsate = valueNoise(t * 0.23 + s / W * 2.3 + c.salt * 3.3, seed + 7);
      final bundle = valueNoise(s / (15 * u) - t * 2.1 + c.salt * 11.3, seed + 13);
      final flick = valueNoise(t * (0.55 + 1.05 * r5) + i * 17.31, seed + 99);
      final envB = (0.14 + 0.86 * patch) * arc;
      final texture = (0.25 + 1.05 * bundle * bundle) * (0.6 + 0.6 * flick * flick);
      final bright = (envB * (0.70 + 0.30 * pulsate) * (1 + 1.6 * swell + 1.1 * ripple + 1.2 * surge) + arc * (0.30 * swell + 0.22 * ripple + 0.16 * surge)) * texture;

      final tall = valueNoise(s / (W * 0.09) + t * 0.05 + c.salt * 5.1, seed + 21);
      final h = math.min(L * 1.15, L * (0.38 + 0.62 * tall) * (0.72 + 0.48 * r2) * persp * (0.78 + 0.22 * envB) * (1 + 0.28 * swell + 0.32 * surge));
      final w = (1.3 + 3.0 * r3 * r3) * u * (0.7 + 0.3 * math.min(bright, 2.5));

      final hb = L * persp * (0.42 + 0.58 * envB) * (0.55 + 0.45 * tall) * (1 + 0.25 * swell + 0.3 * surge) * (0.62 + 0.38 * math.min(bright, 1.5));
      base.add(Offset(x, yh + 0.5 * u));
      for (var k = 0; k < 4; k++) {
        tops[k].add(Offset(x, yh - hb * _sheetFrac[k]));
      }
      crownLow.add(Offset(x, yh - hb * 0.34));
      crownHigh.add(Offset(x, yh - hb * (0.95 + 0.25 * math.min(surge, 1.5))));
      final bb = math.min(bright, 1.8);
      final th = (0.06 + 1.2 * bb * bb) * u;
      hemTop.add(Offset(x, yh - th));
      hemBottom.add(Offset(x, yh + 0.5 * u));
      final fl = math.min(surge + 0.35 * swell, 1.6);
      fringeTop.add(Offset(x, yh + 0.5 * u));
      fringeBottom.add(Offset(x, yh + (0.6 + (1.2 + 7.0 * fl) * math.min(bright, 1.5)) * u));
      fringeSum += fl;

      final bin = (x / binW).toInt().clamp(0, lightBins - 1);
      b.light[bin] += math.min(bright, 2.5) * w / u;

      if (bright <= 0.07) continue;
      final lv = bright < 0.25 ? 0 : (bright < 0.55 ? 1 : (bright < 0.95 ? 2 : (bright < 1.5 ? 3 : 4)));
      final tilt = -(x - W / 2) / W * 0.10;
      final key = (yh / b.bucketH).floor();
      final anchor = key * b.bucketH;
      final group = b.rays.putIfAbsent(key, () => List.generate(_levelAlpha.length, (_) => Path()));
      final tw = w * 0.22;
      final ly = yh - anchor;
      group[lv].addPolygon([
        Offset(x - w / 2, ly),
        Offset(x + tilt * h - tw / 2, ly - h),
        Offset(x + tilt * h + tw / 2, ly - h),
        Offset(x + w / 2, ly),
      ], true);
    }
    Path band(List<Offset> a, List<Offset> z) => Path()..addPolygon([...a, ...z.reversed], true);
    b.hem = band(hemTop, hemBottom);
    b.fringe = band(fringeTop, fringeBottom);
    b.sheet = [for (final tp in tops) band(tp, base)];
    b.crown = band(crownHigh, crownLow);
    b.fringeLevel = n > 0 ? fringeSum / n : 0;
    final norm = c.gain / math.max(W / ds / lightBins * 2.2, 1);
    for (var k = 0; k < lightBins; k++) {
      b.light[k] *= norm;
    }
    return b;
  }

  /// AuroraFX.emission: light at height fraction f above a ray's lower border.
  static RGBA emission(AuroraPalette pal, double f, double haze) {
    final g = math.exp(-f / 0.14) * (1 + 0.7 * math.exp(-f / 0.014));
    final r = pal.wRed * 0.34 * smoothstep(0.15, 0.45, f) * math.exp(-math.max(0, f - 0.45) / 0.30) * (1 - smoothstep(0.80, 1, f));
    final v = pal.wViolet * 0.17 * smoothstep(0.24, 0.58, f) * (1 - smoothstep(0.74, 1, f));
    final green = pal.green.mix(const RGBA(0.55, 0.70, 0.62), haze * 0.45);
    return RGBA(g * green.r + r * pal.red.r + v * pal.violet.r, g * green.g + r * pal.red.g + v * pal.violet.g, g * green.b + r * pal.red.b + v * pal.violet.b);
  }

  static List<RGBA> rayStopColors(AuroraPalette pal, double haze) {
    final out = <RGBA>[];
    for (final f in _rayStops) {
      final e = emission(pal, f, haze);
      final m = math.max(e.r, math.max(e.g, e.b));
      if (m > 1) {
        out.add(RGBA(e.r / m, e.g / m, e.b / m).mix(const RGBA(1, 1, 1), 0.6 * (1 - 1 / m)));
      } else {
        out.add(m > 1e-4 ? RGBA(e.r / m, e.g / m, e.b / m, m) : (out.isEmpty ? pal.red : out.last).alpha(0));
      }
    }
    for (var k = out.length - 1; k > 0; k--) {
      if (out[k].a < 1e-4) out[k] = RGBA(out[k - 1].r, out[k - 1].g, out[k - 1].b, 0);
    }
    return out;
  }

  static RGBA _sheetColor(AuroraPalette pal, int k, double haze) {
    final e = emission(pal, const [0.06, 0.16, 0.34, 0.58][k], haze);
    final a = math.max(math.max(e.r, math.max(e.g, e.b)), 1e-4);
    return RGBA(e.r / a, e.g / a, e.b / a);
  }

  /// A colour at full float precision (faint additive light loses too much in 8 bits).
  static Color _fc(RGBA c) => Color.from(alpha: c.a.clamp(0.0, 1.0), red: c.r.clamp(0.0, 1.0), green: c.g.clamp(0.0, 1.0), blue: c.b.clamp(0.0, 1.0));

  static Paint _plus(Color c) => Paint()
    ..blendMode = BlendMode.plus
    ..color = c;

  static void _drawAurora(Canvas canvas, List<_Curtain> cs, List<_Built> bs, List<List<RGBA>> stops, _Scene sc, AuroraPalette pal, _Activity act,
      bool reflection, double opacity, bool low) {
    final u = sc.u;
    final lift = 1 + 0.30 * act.level;
    final blur = (reflection ? 14 : 10) * u;
    canvas.saveLayer(
        null,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = Color.fromRGBO(0, 0, 0, opacity)
          ..imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur));
    for (var ci = 0; ci < cs.length; ci++) {
      final curtain = cs[ci], b = bs[ci];
      final g = curtain.gain * pal.gain * lift;
      canvas.drawPath(b.crown, _plus(pal.red.mix(pal.violet, 0.2).alpha(math.min(1, 0.055 * pal.wRed * g * (1 + 1.4 * act.surge))).color));
      for (var j = 0; j < b.sheet.length; j++) {
        canvas.drawPath(b.sheet[j], _plus(_sheetColor(pal, j, curtain.haze).alpha(math.min(1, _sheetAlpha[j] * g)).color));
      }
      canvas.drawPath(b.hem, _plus(pal.green.mix(const RGBA(1, 1, 1), 0.2).alpha(math.min(1, 0.5 * g)).color));
      final fringe = pal.wPink * math.min(1, 0.2 + 1.4 * b.fringeLevel);
      canvas.drawPath(b.fringe, _plus(pal.pink.alpha(math.min(1, 0.55 * fringe * g)).color));
    }
    canvas.restore();

    // Tiles keep the reflection to the diffuse light and draw the rays unsoftened.
    if (low && reflection) return;
    final rb = (reflection ? 2.6 : 0.9) * u;
    final layer = Paint()
      ..blendMode = BlendMode.plus
      ..color = Color.fromRGBO(0, 0, 0, opacity);
    if (!low) layer.imageFilter = ui.ImageFilter.blur(sigmaX: rb, sigmaY: rb);
    canvas.saveLayer(null, layer);
    final cull = sc.mirror(sc.H);
    for (var ci = 0; ci < cs.length; ci++) {
      final curtain = cs[ci], b = bs[ci];
      final g = curtain.gain * pal.gain * lift;
      // One gradient per brightness level, anchored at the bucket's lower border (y = 0 locally).
      final paints = <Paint>[
        for (final la in _levelAlpha)
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.linear(Offset.zero, Offset(0, -b.length), [for (final c in stops[ci]) _fc(c.alpha(math.min(1, la * g)))], _rayStops),
      ];
      final keys = b.rays.keys.toList()..sort();
      for (final key in keys) {
        final anchor = key * b.bucketH;
        if (reflection && anchor + b.bucketH < cull) continue;
        final group = b.rays[key]!;
        canvas.save();
        canvas.translate(0, anchor);
        for (var lv = 0; lv < _levelAlpha.length; lv++) {
          canvas.drawPath(group[lv], paints[lv]);
        }
        canvas.restore();
      }
      canvas.drawPath(b.hem, _plus(pal.green.mix(const RGBA(1, 1, 1), 0.3).alpha(math.min(1, 0.5 * g)).color));
      final fringe = pal.wPink * math.min(1, 0.15 + 1.5 * b.fringeLevel);
      canvas.drawPath(b.fringe, _plus(pal.pink.alpha(math.min(1, 0.32 * fringe * g)).color));
    }
    canvas.restore();
  }

  static List<double> _mergedLight(List<_Built> bs) {
    final out = List<double>.filled(lightBins, 0);
    for (final b in bs) {
      for (var k = 0; k < lightBins; k++) {
        out[k] += b.light[k];
      }
    }
    final soft = List<double>.filled(lightBins, 0);
    for (var k = 0; k < lightBins; k++) {
      var s = 0.0, wsum = 0.0;
      for (var d = -3; d <= 3; d++) {
        final j = k + d;
        if (j < 0 || j >= lightBins) continue;
        final wt = 4.0 - d.abs();
        s += out[j] * wt;
        wsum += wt;
      }
      soft[k] = s / wsum;
    }
    return soft;
  }

  // MARK: Land light

  static void _drawLandLight(Canvas canvas, _Scene sc, _AuroraLand land, AuroraPalette pal, _Activity act) {
    final k = 0.10 + 0.10 * act.level + 0.12 * act.surge;
    final col = pal.green.mix(const RGBA(0.75, 0.85, 1), 0.35);
    final top = land.rangeTop, bottom = sc.shore;
    canvas.drawPath(
        land.range,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, bottom), [col.alpha(math.min(1, k)).color, col.alpha(math.min(1, k * 0.25)).color]));
    if (sc.H <= sc.shore) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, sc.shore, sc.W, sc.H - sc.shore));
    canvas.translate(0, 2 * sc.shore);
    canvas.scale(1, -1);
    canvas.drawPath(
        land.range,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, bottom), [col.alpha(math.min(1, k * 0.5)).color, col.alpha(math.min(1, k * 0.12)).color]));
    canvas.restore();
  }

  // MARK: Words

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);

  static void _drawWords(Canvas canvas, EffectLayout p, _Scene sc, double t, double tm, MacEnv env, AuroraPalette pal, _Activity act, List<double> light) {
    final u = sc.u, W = sc.W;
    final stage = p.onStage(t, enter: enter, exit: exit);
    if (stage.isEmpty) return;
    final fs = p.fontSize;
    final binW = W / lightBins;
    double lightAt(double x) {
      final f = x / binW - 0.5;
      final i = f.floor(), fr = f - f.floorToDouble();
      final a = light[i.clamp(0, lightBins - 1)], b = light[(i + 1).clamp(0, lightBins - 1)];
      return math.min(1.6, a + (b - a) * fr);
    }

    final skyLight = pal.green.mix(const RGBA(1, 1, 1), 0.30);
    final litColor = env.colors.text.mix(const RGBA(1, 1, 1), 0.2);
    final unlitColor = env.colors.secondary.mix(env.colors.text, 0.42);
    final placed = <_Placed>[];
    for (final s in stage) {
      final leave = smoothstep(s.line.end - enter, s.line.end - enter + leaveTime, t);
      final alpha = smoothstep(0.3, 1, s.appear) * (1 - smoothstep(0, 0.6, leave));
      if (alpha <= 0.002) continue;
      final rise = (1 - Ease.outCubic(s.appear)) * p.lineHeight * 0.8 - Ease.inOutCubic(leave) * p.lineHeight * 0.85;
      for (final w in s.line.words) {
        final o0 = p.origin(s.line, w, W / 2, sc.cy);
        final o = Offset(o0.dx, o0.dy + rise);
        final age = t - w.start;
        final on = Attack.light(age);
        final feather = math.max(4.0, 9 * u);
        final edge = o.dx + w.width * w.progress(t) + feather * on;
        final fresh = age > 0 ? math.exp(-age / 0.55) * smoothstep(wordLife, wordLife * 0.6, age) : 0.0;
        final glow = on * (0.30 + 0.70 * fresh) * alpha;
        placed.add(_Placed(w, o, edge, feather, on, alpha, glow));
      }
    }

    canvas.drawOval(
        Rect.fromLTWH(W * 0.12, sc.cy - p.lineHeight * 0.95, W * 0.76, p.lineHeight * 1.9),
        Paint()
          ..color = pal.zenith.alpha(0.42).color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 24 * u));

    var block = Rect.zero;
    for (final w in placed) {
      final r = Rect.fromLTRB(w.o.dx - fs, w.o.dy - fs * 1.6, w.o.dx + w.word.width + fs, w.o.dy + fs * 1.6);
      block = block.isEmpty ? r : block.expandToInclude(r);
    }

    void glowLayer() {
      final gb = fs * 0.24;
      canvas.saveLayer(
          block,
          Paint()
            ..blendMode = BlendMode.plus
            ..imageFilter = ui.ImageFilter.blur(sigmaX: gb, sigmaY: gb));
      for (final w in placed) {
        if (w.glow <= 0.01) continue;
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(w.o.dx - 60 * u, -1e5, w.edge, 1e5));
        p.drawWord(canvas, w.word.text, w.o, _q(pal.glow.alpha(math.min(1, 0.55 * w.glow * (1 + 0.4 * act.level))).color));
        canvas.restore();
      }
      canvas.restore();
    }

    glowLayer();
    for (final w in placed) {
      p.drawWord(canvas, w.word.text, w.o.translate(0, fs * 0.04), _q(Color.fromRGBO(0, 0, 0, 0.45 * w.alpha)));
      _wipe(canvas, p, w, unlitColor.alpha(w.alpha), litColor.alpha(w.alpha), 1);
      // The aurora rakes across the letters from above.
      final x0 = w.o.dx, x1 = w.o.dx + math.max(w.word.width, 1);
      final cols = <Color>[], st = <double>[];
      for (var k = 0; k <= 6; k++) {
        final f = k / 6;
        final a = lightAt(x0 + (x1 - x0) * f) * (0.13 + 0.09 * act.level) * w.alpha;
        cols.add(skyLight.alpha(math.min(1, a)).color);
        st.add(f);
      }
      final box = Rect.fromLTRB(x0 - fs * 0.3, w.o.dy - fs * 1.2, x1 + fs * 0.3, w.o.dy + fs * 1.2);
      canvas.saveLayer(box, Paint()..blendMode = BlendMode.plus);
      p.drawWord(canvas, w.word.text, w.o, const Color(0xFFFFFFFF));
      canvas.drawRect(
          box,
          Paint()
            ..blendMode = BlendMode.srcIn
            ..shader = ui.Gradient.linear(Offset(x0, 0), Offset(x1, 0), cols, st));
      canvas.restore();
      if (w.on > 0) {
        final rim = Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = math.max(0.7, 1.0 * u)
          ..color = _q(pal.hot.alpha(math.min(1, (0.20 + 0.16 * act.level) * w.on * w.alpha)).color);
        MacText.drawWith(canvas, w.word.text, p.font, rim, 'au2|${rim.color.toARGB32()}|${rim.strokeWidth.toStringAsFixed(2)}', w.o, anchor: MacAnchor.leading);
      }
    }

    if (sc.H <= sc.shore) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, sc.shore + 1, W, sc.H - sc.shore));
    canvas.translate(0, 2 * sc.shore);
    canvas.scale(1, -1);
    glowLayer();
    final mb = 1.2 * u;
    canvas.saveLayer(
        block,
        Paint()
          ..color = const Color.fromRGBO(0, 0, 0, 0.34)
          ..imageFilter = ui.ImageFilter.blur(sigmaX: mb, sigmaY: mb));
    for (var k = 0; k < _reflectionSmear.length; k++) {
      final (dy, a) = _reflectionSmear[k];
      canvas.save();
      canvas.translate(math.sin(k * 2.3 + tm * 0.9) * 1.4 * u, dy * u);
      for (final w in placed) {
        _wipe(canvas, p, w, unlitColor.alpha(w.alpha * 0.8), litColor.alpha(w.alpha), a);
      }
      canvas.restore();
    }
    canvas.restore();
    canvas.restore();
  }

  /// The word unlit, then lit up to its edge with a soft feathered edge (AuroraFX.wipe); [k] scales
  /// both colours' opacity.
  static void _wipe(Canvas canvas, EffectLayout p, _Placed w, RGBA unlit, RGBA lit, double k) {
    final o = w.o, feather = w.feather, edge = w.edge;
    final done = edge - feather >= o.dx + w.word.width + 1;
    if (!done) p.drawWord(canvas, w.word.text, o, _q(unlit.alpha(k).color));
    if (w.on <= 0) return;
    if (done) {
      p.drawWord(canvas, w.word.text, o, _q(lit.alpha(k).color));
      return;
    }
    final bounds = Rect.fromLTRB(o.dx - feather * 2, o.dy - p.fontSize * 2, o.dx + w.word.width + feather * 3, o.dy + p.fontSize * 2);
    canvas.saveLayer(bounds, Paint());
    p.drawWord(canvas, w.word.text, o, _q(lit.alpha(k).color));
    canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(Offset(edge - feather, 0), Offset(edge + feather, 0), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]));
    canvas.restore();
  }

  // MARK: Twinkles and dust

  static void _drawTwinkles(Canvas canvas, EffectLayout p, _Scene sc, double t, AuroraPalette pal, double detail) {
    final u = sc.u;
    final count = ((sc.W > 900 ? 22 : 14) * detail).floor();
    for (var i = 0; i < count; i++) {
      final (a, b, k) = hash3(i, 8, 41, p.seed);
      final x = a * sc.W;
      final y = sc.top + (sc.shore - sc.top) * (0.05 + 0.78 * b);
      final low = smoothstep(0.4, 0.85, b);
      final tw = 0.5 + 0.5 * math.sin(t * (1.6 + 2.2 * k) + a * 40) * math.sin(t * (0.7 + 0.9 * b) + k * 17);
      final mag = 0.25 + 0.75 * k * k;
      final alpha = mag * (0.35 + 0.65 * tw * (0.5 + 0.5 * low)) * (1 - 0.6 * low);
      final r = (0.5 + 0.9 * mag) * u;
      final col = (k < 0.5 ? pal.starCool : pal.starWarm).alpha(math.min(1, 0.85 * alpha));
      canvas.drawCircle(Offset(x, y), r, _plus(col.color));
      final halo = r * 3.4;
      canvas.drawCircle(
          Offset(x, y),
          halo,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(Offset(x, y), halo, [col.alpha(0.28).color, col.alpha(0).color]));
    }
  }

  static void _drawDust(Canvas canvas, EffectLayout p, _Scene sc, double t, AuroraPalette pal, double detail, _Activity act) {
    final u = sc.u, W = sc.W;
    final count = (28 * detail).floor();
    if (count <= 0) return;
    final col = pal.green.mix(const RGBA(0.85, 0.92, 1), 0.6);
    for (var i = 0; i < count; i++) {
      final (a, b, k) = hash3(i, 9, 23, p.seed);
      final fall = (0.006 + 0.010 * k) * sc.sky;
      var x = a * W + math.sin(t * (0.13 + 0.09 * b) + k * 6.283) * 14 * u * (0.4 + k) + t * 3 * u * (0.2 + k);
      x = x.remainder(W);
      if (x < 0) x += W;
      final span = sc.H - sc.top;
      var y = sc.top + (b * span + t * fall).remainder(span);
      if (y < sc.top) y += span;
      final glint = math.pow(math.max(0.0, math.sin(t * (0.9 + 1.3 * k) + a * 31)), 12).toDouble();
      final alpha = (0.05 + 0.10 * (0.5 + 0.5 * act.level) + 0.45 * glint) * (0.4 + 0.6 * a);
      final r = (0.5 + 0.9 * k * k) * u;
      canvas.drawCircle(Offset(x, y), r, _plus(col.alpha(math.min(1, alpha)).color));
    }
  }

  // MARK: Plates

  static double plateScale(double W) => math.min(2.0, 3072.0 / math.max(W, 1));

  static void _linear(Canvas c, Rect rect, double y0, double y1, List<(double, RGBA)> stops, [double alpha = 1]) {
    c.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, y0), Offset(0, y1), [for (final s in stops) s.$2.alpha(alpha).color], [for (final s in stops) s.$1]));
  }

  static void _blob(Canvas c, Offset at, double r, RGBA col) {
    if (r <= 0) return;
    c.drawCircle(at, r, Paint()..shader = ui.Gradient.radial(at, r, [col.color, col.alpha(0.45).color, col.alpha(0).color], const [0, 0.45, 1]));
  }

  static ui.Image _record(double W, double H, double y0, void Function(Canvas c) draw) {
    final scale = plateScale(W);
    final pxW = math.max(1, (W * scale).round()), pxH = math.max(1, (H * scale).round());
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(pxW / W, pxH / H);
    c.translate(0, -y0);
    draw(c);
    final pic = rec.endRecording();
    final img = pic.toImageSync(pxW, pxH);
    pic.dispose();
    return img;
  }

  static ui.Image _backPlate(_Scene sc, AuroraPalette pal, int seed, bool low) => _record(sc.W, sc.H, 0, (cg) {
        final W = sc.W, H = sc.H, u = sc.u, shore = sc.shore;
        final skyH = math.max(shore - sc.top, 1.0);
        _linear(cg, Rect.fromLTWH(0, 0, W, shore), sc.top, shore,
            [(0, pal.zenith), (0.55, pal.zenith.mix(pal.horizon, 0.38)), (0.86, pal.horizon), (1, pal.horizon.mix(pal.horizonGlow, 0.6))]);
        _linear(cg, Rect.fromLTWH(0, shore - skyH * 0.42, W, skyH * 0.42), shore - skyH * 0.42, shore,
            [(0, pal.airglow.alpha(0)), (0.55, pal.airglow.alpha(0.07)), (0.82, pal.airglow.alpha(0.045)), (1, pal.airglow.alpha(0.0))]);

        final mwStart = Offset(W * 0.06, shore + skyH * 0.05);
        final mwEnd = Offset(W * 0.80, sc.top - skyH * 0.10);
        (Offset, Offset) mw(double f) {
          final bend = math.sin(f * math.pi) * skyH * 0.10;
          final x = mwStart.dx + (mwEnd.dx - mwStart.dx) * f;
          final y = mwStart.dy + (mwEnd.dy - mwStart.dy) * f - bend;
          final dx = mwEnd.dx - mwStart.dx, dy = mwEnd.dy - mwStart.dy - math.cos(f * math.pi) * math.pi * skyH * 0.10;
          final len = math.max(math.sqrt(dx * dx + dy * dy), 1.0);
          return (Offset(x, y), Offset(-dy / len, dx / len));
        }

        final bandW = math.min(W, skyH) * 0.16;
        cg.save();
        cg.clipRect(Rect.fromLTWH(0, 0, W, shore));
        final blobs = low ? 40 : 70;
        for (var i = 0; i < blobs; i++) {
          final (a, b, c) = hash3(i, 61, 5, seed);
          final (pt, nrm) = mw(a);
          final off = (b - 0.5) * bandW * 0.8;
          final r = bandW * (0.45 + 0.7 * c);
          final core = 0.55 + 0.45 * math.sin(a * math.pi);
          _blob(cg, pt + nrm * off, r, pal.milky.alpha(0.030 * core));
        }
        for (var i = 0; i < (low ? 16 : 28); i++) {
          final (a, b, c) = hash3(i, 62, 9, seed);
          final (pt, nrm) = mw(0.12 + 0.8 * a);
          final off = (0.05 + 0.18 * (b - 0.5)) * bandW;
          final r = bandW * (0.12 + 0.20 * c);
          _blob(cg, pt + nrm * off, r, pal.zenith.alpha(0.38));
        }
        final dust = low ? 260 : 620;
        for (var i = 0; i < dust; i++) {
          final (a, b, c) = hash3(i, 63, 3, seed);
          final (pt, nrm) = mw(a);
          final g = (b + c + hash3(i, 64, 4, seed).$1 - 1.5) * 0.9;
          final x = pt.dx + nrm.dx * g * bandW, y = pt.dy + nrm.dy * g * bandW;
          if (y >= shore - 2) continue;
          final r = math.max(0.32, 0.45 * u) * (0.7 + 0.6 * c);
          final al = ((0.18 + 0.30 * c) * (1 - g.abs())).clamp(0.0, 1.0);
          cg.drawOval(Rect.fromLTWH(x - r, y - r, r * 2, r * 2), Paint()..color = RGBA(0.92, 0.92, 0.95, al).color);
        }
        cg.restore();

        final count = math.min(low ? 300.0 : 900.0, math.max(60.0, W * skyH / (low ? 2600 : 1300))).floor();
        final reflections = <(Offset, double, RGBA)>[];
        for (var i = 0; i < count; i++) {
          final (a, b, c) = hash3(i, 3, 71, seed);
          final (m, tint, _) = hash3(i, 5, 13, seed);
          final x = a * W;
          final y = sc.top + skyH * b * 0.98;
          final ext = 1 - 0.75 * smoothstep(0.55, 1.0, b);
          final mag = m * m * m;
          final r = math.max(0.38, (0.42 + 1.15 * mag) * u);
          final col = tint < 0.35 ? pal.starCool : (tint < 0.8 ? const RGBA(0.94, 0.95, 1) : pal.starWarm);
          final alpha = (0.25 + 0.75 * (0.35 * c + 0.65 * mag)) * ext;
          if (mag > 0.42) _blob(cg, Offset(x, y), r * 3.6, col.alpha(0.20 * alpha));
          cg.drawOval(Rect.fromLTWH(x - r, y - r, r * 2, r * 2), Paint()..color = col.alpha(math.min(1, alpha)).color);
          if (mag > 0.3) reflections.add((Offset(x, y), r, col.alpha(alpha)));
        }

        final lakeH = H - shore;
        if (lakeH > 0) {
          final reach = math.min(lakeH / skyH, 1.0);
          _linear(cg, Rect.fromLTWH(0, shore, W, lakeH), shore, H, [
            (0, pal.horizon.mix(pal.horizonGlow, 0.6).mix(pal.water, 0.35)),
            (0.25, pal.horizon.mix(pal.water, 0.45)),
            (1, pal.horizon.mix(pal.zenith, math.min(1, reach * 1.2)).mix(pal.water, 0.62)),
          ]);
          _linear(cg, Rect.fromLTWH(0, shore, W, lakeH), shore, shore + math.min(skyH * 0.42, lakeH),
              [(0, pal.airglow.alpha(0.03)), (0.6, pal.airglow.alpha(0.04)), (1, pal.airglow.alpha(0))]);
          for (final (pt, r, col) in reflections) {
            final y = sc.mirror(pt.dy);
            if (!(y < H + r && y > shore + 1)) continue;
            final depth = (y - shore) / lakeH;
            cg.drawOval(Rect.fromLTWH(pt.dx - r * 0.9, y - r * 1.6, r * 1.8, r * 3.2), Paint()..color = col.alpha(0.42 * (1 - 0.5 * depth)).color);
          }
        }
      });

  static ui.Image _frontPlate(_Scene sc, _AuroraLand land, AuroraPalette pal) => _record(sc.W, sc.H - land.plateTop, land.plateTop, (cg) {
        final W = sc.W, H = sc.H, u = sc.u, shore = sc.shore;
        void scenery(double k) {
          cg.save();
          cg.clipPath(land.range);
          _linear(cg, Rect.fromLTWH(0, land.rangeTop, W, shore - land.rangeTop), land.rangeTop, shore,
              [(0, pal.snow), (0.45, pal.snow.mix(pal.rock, 0.45)), (1, pal.rock.mix(pal.horizon, 0.25))], k);
          cg.drawPath(land.shade, Paint()..color = pal.rock.mix(pal.snow, 0.32).alpha(0.78 * k).color);
          cg.drawPath(land.ribs, Paint()..color = pal.rock.alpha(0.45 * k).color);
          _linear(cg, Rect.fromLTWH(0, shore - sc.sky * 0.08, W, sc.sky * 0.08), shore - sc.sky * 0.08, shore, [(0, pal.horizon.alpha(0)), (1, pal.horizon.alpha(0.65))], k);
          cg.restore();
          cg.drawPath(land.hills, Paint()..color = pal.forest.mix(pal.horizon, 0.22).alpha(k).color);
          cg.drawPath(land.trees, Paint()..color = pal.forest.alpha(k).color);
        }

        scenery(1);
        if (H > shore) {
          cg.save();
          cg.clipRect(Rect.fromLTWH(0, shore, W, H - shore));
          cg.save();
          cg.translate(0, 2 * shore);
          cg.scale(1, -1);
          scenery(0.86);
          cg.restore();
          final lakeH = H - shore;
          _linear(cg, Rect.fromLTWH(0, shore, W, lakeH), shore, H, [(0, pal.water.alpha(0.18)), (1, pal.water.alpha(0.55))]);
          cg.drawRect(Rect.fromLTWH(0, shore, W, math.max(0.6, 0.7 * u)), Paint()..color = pal.horizonGlow.alpha(0.16).color);
          final lines = math.min(90.0, math.max(16.0, lakeH / (2.4 * u))).floor();
          for (var i = 0; i < lines; i++) {
            final (a, b, c) = hash3(i, 77, 19, W.round() + 5);
            final depth = math.pow(b, 1.7).toDouble();
            final y = shore + 2 + depth * (lakeH - 2);
            final len = W * (0.05 + 0.30 * c) * (0.4 + depth);
            final x = a * W - len / 2;
            final th = math.max(0.5, (0.5 + 1.4 * depth) * u);
            final col = pal.horizonGlow.mix(pal.airglow, 0.3);
            cg.drawRect(Rect.fromLTWH(x, y, len, th), Paint()..color = col.alpha((0.035 + 0.05 * c) * (1 - 0.4 * depth)).color);
          }
          cg.restore();
        }
      });
}

class _Scene {
  const _Scene(this.W, this.H, this.top, this.sky, this.u, this.shore, this.cy, this.wide);
  final double W, H, top, sky, u, shore, cy, wide;
  double mirror(double y) => 2 * shore - y;
}

class _Curtain {
  const _Curtain(this.hem, this.length, this.gain, this.spacing, this.rho, this.bow, this.reach, this.haze, this.extent, this.salt, this.phase);
  final double hem, length, gain, spacing, rho, bow, reach, haze, extent;
  final int salt;
  final double phase;
}

class _Built {
  final rays = <int, List<Path>>{};
  double bucketH = 1, length = 1;
  Path hem = Path(), fringe = Path(), crown = Path();
  List<Path> sheet = const [];
  final light = List<double>.filled(AuroraStyle.lightBins, 0);
  double fringeLevel = 0;
}

class _Pulse {
  const _Pulse(this.x, this.light, this.lean, this.age);
  final double x, light, lean, age;
}

class _Front {
  const _Front(this.x, this.a, this.sigma);
  final double x, a, sigma;
}

class _Activity {
  final pulses = <_Pulse>[];
  final fronts = <_Front>[];
  double surge = 0, level = 0;
}

class _Placed {
  const _Placed(this.word, this.o, this.edge, this.feather, this.on, this.alpha, this.glow);
  final EWord word;
  final Offset o;
  final double edge, feather, on, alpha, glow;
}

/// Cached plates (pictures rasterised once per canvas and colours).
abstract final class _AuroraPlates {
  static final _entries = <String, ui.Image>{};

  static ui.Image image(String key, ui.Image Function() render) {
    final hit = _entries.remove(key);
    if (hit != null) {
      _entries[key] = hit;
      return hit;
    }
    final img = render();
    _entries[key] = img;
    while (_entries.length > 4) {
      _entries.remove(_entries.keys.first)?.dispose();
    }
    return img;
  }
}

/// AuroraLand: the range (low in the middle), its shaded flanks and rock ribs, the forested hills
/// and the spruces, built once per canvas.
class _AuroraLand {
  _AuroraLand(this.range, this.shade, this.ribs, this.hills, this.trees, this.rangeTop, this.plateTop);
  final Path range, shade, ribs, hills, trees;
  final double rangeTop, plateTop;

  static final _cache = <String, _AuroraLand>{};

  static _AuroraLand make(_Scene sc, int seed) {
    final key = '${sc.W.round()}x${sc.H.round()}|${sc.top.round()}|$seed';
    final hit = _cache[key];
    if (hit != null) return hit;
    final built = _build(sc, seed);
    if (_cache.length >= 4) _cache.remove(_cache.keys.first);
    return _cache[key] = built;
  }

  static double rangeHeight(double x, _Scene sc, int seed) {
    final xn = x / sc.W;
    final side = smoothstep(0.12, 0.50, (xn - 0.5).abs());
    final scale = 0.24 * sc.sky;
    var n = 0.0, amp = 0.55, f = x / scale;
    for (var o = 0; o < 5; o++) {
      final v = valueNoise(f + o * 13.1, seed + o * 977);
      n += amp * (1 - (2 * v - 1).abs());
      amp *= 0.47;
      f *= 2.07;
    }
    final shape = 0.30 + 0.70 * math.pow(math.min(n / 1.0, 1.0), 1.6);
    return sc.sky * (0.030 + (0.025 + 0.24 * math.pow(side, 1.2)) * shape);
  }

  static double hillHeight(double x, _Scene sc, int seed) {
    final xn = x / sc.W;
    final side = smoothstep(0.10, 0.50, (xn - 0.5).abs());
    final f = x / (0.14 * sc.sky);
    final n = 0.6 * valueNoise(f, seed + 31) + 0.3 * valueNoise(f * 2.3 + 5, seed + 37) + 0.1 * valueNoise(f * 5.1 + 9, seed + 41);
    return sc.sky * (0.006 + (0.008 + 0.075 * math.pow(side, 1.4)) * n);
  }

  static _AuroraLand _build(_Scene sc, int seed) {
    final W = sc.W, u = sc.u, shore = sc.shore;
    final step = math.max(2.0, 2.5 * u);
    final n = (W / step).toInt() + 2;
    var top = shore;
    final ridge = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final x = math.min(i * step, W + 2) - 1;
      final y = shore - rangeHeight(x, sc, seed);
      ridge.add(Offset(x, y));
      top = math.min(top, y);
    }
    final range = Path()..addPolygon([Offset(-2, shore + 1), ...ridge, Offset(W + 2, shore + 1)], true);

    final shade = Path();
    final win = math.max(3, (0.03 * W / step).toInt());
    var i = win;
    while (i < ridge.length - win) {
      final y = ridge[i].dy;
      var peak = shore - y > 8 * u;
      if (peak) {
        for (var k = i - win; k <= i + win; k++) {
          if (k != i && ridge[k].dy < y) {
            peak = false;
            break;
          }
        }
      }
      if (!peak) {
        i++;
        continue;
      }
      var j = i + 1, lowest = i;
      while (j < ridge.length - 1) {
        if (ridge[j].dy > ridge[lowest].dy) lowest = j;
        if (ridge[j].dy < ridge[lowest].dy - 4 * u) break;
        j++;
      }
      final (a, _, _) = hash3(i, 97, 3, seed);
      final tp = ridge[i], saddle = ridge[lowest];
      final drop = shore - tp.dy;
      final lean = drop * (0.10 + 0.30 * a);
      final face = <Offset>[tp, ...ridge.sublist(i + 1, lowest + 1), Offset(saddle.dx + (shore - saddle.dy) * 0.12, shore + 1)];
      for (var k = 5; k >= 1; k--) {
        final f = k / 5;
        final jog = (hash3(i, 98 + k, 5, seed).$1 - 0.5) * drop * 0.10 * (1 - f * 0.5);
        face.add(Offset(tp.dx + lean * f + jog, tp.dy + drop * f));
      }
      shade.addPolygon(face, true);
      i = math.max(lowest, i + 1);
    }

    final ribs = Path();
    for (var i = 2; i < ridge.length - 2; i++) {
      final (a, b, c) = hash3(i, 91, 7, seed);
      if (a >= 0.20) continue;
      final p0 = ridge[i];
      final hgt = shore - p0.dy;
      if (hgt <= 6 * u) continue;
      final slope = (ridge[i + 1].dy - ridge[i - 1].dy) / (2 * step);
      final dir = slope > 0 ? 1.0 : -1.0;
      final len = hgt * (0.06 + 0.22 * b);
      final wdt = (0.7 + 1.8 * c) * u;
      final drift = dir * len * (0.35 + 0.5 * slope.abs()) * (0.6 + 0.6 * c);
      ribs
        ..moveTo(p0.dx - wdt * 0.5, p0.dy + 1)
        ..quadraticBezierTo(p0.dx + drift * 0.3 - wdt, p0.dy + len * 0.55, p0.dx + drift, p0.dy + len)
        ..quadraticBezierTo(p0.dx + drift * 0.3 + wdt, p0.dy + len * 0.45, p0.dx + wdt * 0.5, p0.dy + 1)
        ..close();
    }

    final hillRidge = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final x = math.min(i * step, W + 2) - 1;
      hillRidge.add(Offset(x, shore - hillHeight(x, sc, seed)));
    }
    final hills = Path()..addPolygon([Offset(-2, shore + 1), ...hillRidge, Offset(W + 2, shore + 1)], true);

    final trees = Path();
    var x = -4.0;
    var k = 0;
    while (x < W + 4) {
      final (a, b, c) = hash3(k, 93, 11, seed);
      k++;
      final xn = x / W;
      final side = smoothstep(0.06, 0.46, (xn - 0.5).abs());
      x += (1.6 + 4.5 * a) * u * (1.4 - 0.6 * side);
      if (b >= 0.18 + 0.82 * side) continue;
      final ix = ((x + 1) / step).toInt().clamp(0, hillRidge.length - 1);
      final baseY = hillRidge[ix].dy + (1.5 + 2.5 * c) * u;
      final h = sc.sky * (0.012 + 0.07 * math.pow(side, 1.6) + 0.014 * c) * (0.75 + 0.5 * b);
      _spruce(trees, x, baseY, h, seed, k, u);
    }
    return _AuroraLand(range, shade, ribs, hills, trees, top, math.max(0, (top - 4).floorToDouble()));
  }

  static void _spruce(Path p, double x, double baseY, double h, int seed, int k, double u) {
    final tiers = math.max(4, math.min(11, (h / (2.2 * u)).toInt()));
    final apex = Offset(x, baseY - h);
    final right = <Offset>[], left = <Offset>[];
    for (var t = 1; t <= tiers; t++) {
      final f = t / tiers;
      final (a, b, _) = hash3(k, 95 + t, 13, seed);
      final y = baseY - h + h * 0.92 * math.pow(f, 0.92);
      final hw = h * (0.05 + 0.17 * f) * (0.8 + 0.4 * a);
      final tierH = h * 0.92 / tiers;
      right.add(Offset(x + hw, y + tierH * 0.15));
      right.add(Offset(x + hw * (0.30 + 0.2 * b), y + tierH * 0.45));
      left.add(Offset(x - hw * (0.95 + 0.1 * b), y + tierH * 0.15));
      left.add(Offset(x - hw * (0.30 + 0.2 * a), y + tierH * 0.45));
    }
    p.addPolygon([
      apex,
      apex,
      ...right,
      Offset(x + math.max(0.5, 0.06 * h), baseY + h * 0.03),
      Offset(x - math.max(0.5, 0.06 * h), baseY + h * 0.03),
      ...left.reversed,
    ], true);
  }
}

double _wrapHue(double h) => h - h.floorToDouble();

double _hueDelta(double a, double b) {
  var d = _wrapHue(b - a);
  if (d > 0.5) d -= 1;
  return d;
}

(double, double, double) _hsvOf(RGBA c) {
  final mx = math.max(c.r, math.max(c.g, c.b)), mn = math.min(c.r, math.min(c.g, c.b)), d = mx - mn;
  var h = 0.0;
  if (d > 0) {
    if (mx == c.r) {
      h = (c.g - c.b) / d;
    } else if (mx == c.g) {
      h = (c.b - c.r) / d + 2;
    } else {
      h = (c.r - c.g) / d + 4;
    }
    h /= 6;
    if (h < 0) h += 1;
  }
  return (h, mx == 0 ? 0 : d / mx, mx);
}

/// AuroraPalette: a natural aurora by default, leaning towards the album's colours.
class AuroraPalette {
  factory AuroraPalette(LyricColors colors, AlbumBackground? background) {
    final hl = RGBA(colors.highlight.r, colors.highlight.g, colors.highlight.b);
    var (hue, sat, _) = _hsvOf(hl);
    if (sat < 0.15 && background != null) {
      for (final c in [background.light, background.surface]) {
        final v = _hsvOf(RGBA(c.r, c.g, c.b));
        if (v.$2 >= 0.15) {
          hue = v.$1;
          sat = v.$2;
          break;
        }
      }
    }
    final pull = (background == null ? 0.22 : 0.85) * smoothstep(0.12, 0.45, sat);
    double near(double c, double w) {
      final d = _hueDelta(hue, c).abs() / w;
      return math.exp(-d * d);
    }

    final warm = near(0.04, 0.09), blue = near(0.59, 0.09), cyan = near(0.50, 0.07);
    final violetish = near(0.76, 0.08), pinkish = near(0.91, 0.07);
    final gHue = _wrapHue(0.365 + pull * _hueDelta(0.365, hue).clamp(-0.035, 0.13));
    final rHue = _wrapHue(0.965 + pull * _hueDelta(0.965, hue).clamp(-0.06, 0.08));
    final green = rgbaHsv(gHue, 0.80 - 0.10 * pull * cyan, 1.0);
    final red = rgbaHsv(rHue, 0.82, 1.0);
    final violet = rgbaHsv(_wrapHue(0.70 + 0.05 * pull * (violetish - blue)), 0.62, 1.0);
    final pink = rgbaHsv(_wrapHue(0.925 + 0.04 * pull * (pinkish - warm)), 0.58, 1.0);
    final wRed = 0.6 + pull * (1.1 * warm + 0.45 * pinkish + 0.35 * violetish);
    final wViolet = 0.5 + pull * (0.9 * blue + 0.7 * violetish + 0.35 * cyan);
    final wPink = 0.45 + pull * (1.1 * pinkish + 0.45 * violetish + 0.35 * warm);

    RGBA toLum(RGBA c, double l) {
      final cur = math.max(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 1e-4);
      final k = l / cur;
      return RGBA(math.min(1, c.r * k), math.min(1, c.g * k), math.min(1, c.b * k));
    }

    var zen = const RGBA(0.008, 0.013, 0.036), hor = const RGBA(0.040, 0.058, 0.090);
    var tint = const RGBA(0.30, 0.40, 0.60);
    if (background != null) {
      final sh = RGBA(background.shadow.r, background.shadow.g, background.shadow.b);
      final su = RGBA(background.surface.r, background.surface.g, background.surface.b);
      zen = zen.mix(toLum(sh.mix(su, 0.3), 0.015), 0.7);
      hor = hor.mix(toLum(su, 0.065), 0.68);
      tint = tint.mix(toLum(su, 0.40), 0.55);
    }
    return AuroraPalette._(
      green: green,
      red: red,
      violet: violet,
      pink: pink,
      wRed: wRed,
      wViolet: wViolet,
      wPink: wPink,
      hot: green.mix(const RGBA(1, 1, 1), 0.45),
      glow: green.mix(const RGBA(1, 1, 1), 0.38),
      zenith: zen,
      horizon: hor,
      horizonGlow: hor.mix(const RGBA(0.30, 0.32, 0.34), 0.18),
      airglow: const RGBA(0.38, 0.78, 0.52).mix(green, 0.35),
      milky: const RGBA(0.86, 0.84, 0.80).mix(tint, 0.15),
      rock: const RGBA(0.020, 0.025, 0.036).mix(toLum(tint, 0.022), 0.4),
      snow: const RGBA(0.24, 0.275, 0.33).mix(toLum(tint, 0.27), 0.3),
      forest: const RGBA(0.006, 0.009, 0.012),
      water: const RGBA(0.004, 0.008, 0.016).mix(toLum(tint, 0.008), 0.4),
      starCool: const RGBA(0.78, 0.86, 1.0),
      starWarm: const RGBA(1.0, 0.86, 0.68),
      gain: 1.0,
    );
  }

  const AuroraPalette._({
    required this.green,
    required this.red,
    required this.violet,
    required this.pink,
    required this.wRed,
    required this.wViolet,
    required this.wPink,
    required this.hot,
    required this.glow,
    required this.zenith,
    required this.horizon,
    required this.horizonGlow,
    required this.airglow,
    required this.milky,
    required this.rock,
    required this.snow,
    required this.forest,
    required this.water,
    required this.starCool,
    required this.starWarm,
    required this.gain,
  });

  final RGBA green, red, violet, pink;
  final double wRed, wViolet, wPink;
  final RGBA hot, glow, zenith, horizon, horizonGlow, airglow, milky, rock, snow, forest, water, starCool, starWarm;
  final double gain;

  /// The tones baked into the plates.
  String get key => [zenith, horizon, horizonGlow, airglow, milky, rock, snow, forest, water].map((c) => c.color.toARGB32()).join(',');
}
