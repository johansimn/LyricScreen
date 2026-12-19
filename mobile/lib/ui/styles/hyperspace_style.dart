// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Hyperspace, ported from HyperspaceStyle.swift: a jump through hyperspace. The camera flies down
/// the axis of a deep 3D starfield whose stars smear into motion-blurred streaks (faint at the tail,
/// brightest at the head, a hot core and a bloom), coloured by their temperature and Doppler-shifted
/// at warp. The ship's speed is one curve of song time: it surges on every word and jumps on every
/// line (a stretch, a flash, a shock ring), and every position comes from its integral. A vortex of
/// gas forms at warp, nebulae and dust slide past with parallax, and the word flies in out of the
/// tunnel's throat, lit by the scene.
class HyperspaceStage extends StatelessWidget {
  const HyperspaceStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) =>
      MacStyleStage<HyperspacePrepared>(style: const HyperspaceStyle(), args: args);
}

class _Word {
  _Word(this.text, this.start, this.end, this.enterStart, this.enterDur, this.exitStart, this.exitDur, this.turnDir,
      this.fit, this.width);
  final String text;
  final double start, end, enterStart, enterDur, exitStart, exitDur, turnDir, fit, width;
}

class _Star {
  _Star(this.x, this.y, this.phase, this.kelvin, this.lum, this.size);
  final double x, y, phase, kelvin, lum, size;
}

class _Filament {
  _Filament(this.angle, this.radius, this.width, this.length, this.phases, this.tint);
  final double angle, radius, width, length;
  final List<double> phases;
  final int tint;
}

class _Puff {
  _Puff(this.dx, this.dy, this.dz, this.radius, this.alpha, this.tint, this.dark);
  final double dx, dy, dz, radius, alpha;
  final int tint;
  final bool dark;
}

class _Cloud {
  _Cloud(this.x, this.y, this.phase, this.puffs);
  final double x, y, phase;
  final List<_Puff> puffs;
}

class _Mote {
  _Mote(this.x, this.y, this.phase, this.size);
  final double x, y, phase, size;
}

class _FarStar {
  _FarStar(this.x, this.y, this.size, this.alpha, this.kelvin);
  final double x, y, size, alpha, kelvin;
}

/// `HyperspaceStyle.Flight`: the ship's speed and the distance flown, tabulated at [rate] Hz.
class _Flight {
  _Flight(this.t0, this.rate, this.cruise, this.peak, this.v, this.d);
  final double t0, rate, cruise, peak;
  final List<double> v, d;

  double velocity(double t) {
    final x = (t - t0) * rate;
    if (x <= 0) return v.isEmpty ? cruise : v.first;
    final i = x.floor();
    if (i + 1 >= v.length) return v.isEmpty ? cruise : v.last;
    final f = x - i;
    return v[i] + (v[i + 1] - v[i]) * f;
  }

  double distance(double t) {
    final x = (t - t0) * rate;
    if (d.isEmpty) return t * cruise;
    if (x <= 0) return d.first + (t - t0) * cruise;
    final i = x.floor();
    if (i + 1 >= d.length) return d.last + (t - t0 - (d.length - 1) / rate) * cruise;
    final s = x - i, h = 1 / rate;
    final s2 = s * s, s3 = s2 * s;
    return (2 * s3 - 3 * s2 + 1) * d[i] + (s3 - 2 * s2 + s) * h * v[i] + (-2 * s3 + 3 * s2) * d[i + 1] + (s3 - s2) * h * v[i + 1];
  }

  double warp(double t) => clamp01((velocity(t) - cruise) / math.max(peak, 0.01));
}

class HyperspacePrepared {
  HyperspacePrepared(this.words, this.jumps, this.stars, this.filaments, this.clouds, this.motes, this.far, this.flight, this.font,
      this.fontSize, this.unit, this.width, this.height, this.duration, this.seed);
  final List<_Word> words;
  final List<double> jumps;
  final List<_Star> stars;
  final List<_Filament> filaments;
  final List<_Cloud> clouds;
  final List<_Mote> motes;
  final List<_FarStar> far;
  final _Flight flight;
  final MacFont font;
  final double fontSize, unit, width, height, duration;
  final int seed;
}

class _Camera {
  _Camera(this.cx, this.cy, this.focal, double roll, double yaw, double pitch, this.stretchX)
      : cr = math.cos(roll),
        sr = math.sin(roll),
        cyaw = math.cos(yaw),
        syaw = math.sin(yaw),
        cp = math.cos(pitch),
        sp = math.sin(pitch);
  final double cx, cy, focal, stretchX;
  final double cr, sr, cyaw, syaw, cp, sp;

  /// Screen position and camera-space depth of a world point, or null behind the lens.
  (double, double, double)? project(double x, double y, double z) {
    final xr = x * cr - y * sr, yr = x * sr + y * cr;
    final x1 = xr * cyaw + z * syaw;
    final z1 = -xr * syaw + z * cyaw;
    final y2 = yr * cp - z1 * sp;
    final z2 = yr * sp + z1 * cp;
    if (z2 <= 0.02) return null;
    final s = focal / z2;
    return (cx + x1 * s * stretchX, cy + y2 * s, z2);
  }

  /// Where the flight axis meets infinity.
  Offset get vanishing {
    const z = 1e4;
    final x1 = z * syaw, z1 = z * cyaw;
    final y2 = -z1 * sp, z2 = z1 * cp;
    final s = focal / z2;
    return Offset(cx + x1 * s * stretchX, cy + y2 * s);
  }
}

/// `HyperspaceStyle.Palette`: deep space, the tunnel's gas and the nebulae, folded toward the album.
class _Palette {
  _Palette._(this.deepA, this.deepB, this.deepC, this.gas, this.nebula, this.throat, this.flash, this.glow);
  final RGBA deepA, deepB, deepC;
  final List<RGBA> gas, nebula;
  final RGBA throat, flash, glow;

  factory _Palette(MacEnv env) {
    final hot = env.colors.highlight.alpha(1);
    final album = env.album;
    const ice = RGBA(0.56, 0.78, 1.0);
    final light = album?.light ?? ice;
    final shadow = album?.shadow ?? const RGBA(0.012, 0.016, 0.040);
    final surface = album?.surface ?? const RGBA(0.05, 0.07, 0.18);
    final k = album == null ? 0.0 : 1.0;
    final vivid = light.saturated(0.55, value: 1), vividHot = hot.saturated(0.55, value: 1);
    return _Palette._(
      const RGBA(0.006, 0.008, 0.022).mix(shadow, 0.22 * k),
      const RGBA(0.020, 0.016, 0.055).mix(surface, 0.16 * k + 0.05),
      const RGBA(0.004, 0.010, 0.026).mix(shadow, 0.20 * k),
      [
        const RGBA(0.46, 0.68, 1.00).mix(vivid, 0.82 * k),
        const RGBA(0.36, 0.86, 1.00).mix(vivid, 0.55 * k),
        const RGBA(0.54, 0.50, 1.00).mix(vividHot, 0.72 * k),
      ],
      [
        const RGBA(0.95, 0.32, 0.55).mix(hot, 0.45 * k),
        const RGBA(0.22, 0.72, 0.82).mix(light, 0.40 * k),
        const RGBA(0.40, 0.42, 1.00).mix(surface.saturated(0.5, value: 0.9), 0.40 * k),
      ],
      const RGBA(0.70, 0.84, 1.00).mix(light, 0.25 * k),
      const RGBA(0.86, 0.93, 1.00).mix(light, 0.12 * k),
      hot.mix(ice, album == null ? 0.75 : 0.35).mix(const RGBA(1, 1, 1), 0.25),
    );
  }
}

/// Fully transparent black. Gradients fade to the stop colour at zero alpha instead, because
/// SwiftUI interpolates them premultiplied (a fade to black-transparent would darken here).
const _clear = Color(0x00000000);
const _white = RGBA(1, 1, 1);

class HyperspaceStyle extends MacStyle<HyperspacePrepared> {
  const HyperspaceStyle();

  static const zNear = 0.06;
  static const zFar = 26.0;
  static const cloudDepth = 64.0;
  static const moteDepth = 3.6;

  @override
  String get id => 'hyperspace';

  @override
  HyperspacePrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final unit = math.max(math.min(math.min(W / 1512, H / 560), env.maxContentScale), 0.18);
    final fullBoost = env.fullScreen ? 1.22 : 1.0;
    final fontSize = math.max(18.0, math.min(math.min(W * 0.17, H * 0.22), 118 * unit * env.sizeScale * fullBoost));
    final font = MacFont.lyric(env.font, fontSize);
    final reduce = env.reduceMotion;

    final raw = <(String, double, double, bool)>[];
    for (final line in tl.lines) {
      if (line.words.isEmpty) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        raw.add((text, line.start, math.max(line.end, line.start + 0.65), true));
      } else {
        var first = true;
        for (final w in line.words) {
          final text = w.text.trim();
          if (text.isEmpty) continue;
          raw.add((text, w.start, math.max(w.end, w.start + 0.20), first));
          first = false;
        }
      }
    }
    raw.sort((a, b) => a.$2.compareTo(b.$2));
    final n = raw.length;
    final outStarts = List<double>.filled(n, 0), outDurs = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final item = raw[i];
      if (i + 1 < n) {
        final nextStart = raw[i + 1].$2;
        final gapNext = math.max(nextStart - item.$3, 0.0);
        if (gapNext >= 0.32) {
          outDurs[i] = 0.20;
          outStarts[i] = item.$3 + 0.06;
        } else {
          final d = math.min(0.16, math.max(0.06, 0.05 + gapNext * 0.35));
          outDurs[i] = d;
          outStarts[i] = math.min(item.$3 + 0.04, math.max(item.$2 + 0.06, nextStart - 0.06 - d));
        }
      } else {
        outDurs[i] = 0.24;
        outStarts[i] = item.$3 + 0.08;
      }
    }
    final words = <_Word>[];
    for (var i = 0; i < n; i++) {
      final item = raw[i];
      final gapPrev = i == 0 ? math.max(item.$2, 0.40) : math.max(item.$2 - raw[i - 1].$3, 0.0);
      final naturalLead = math.min(0.28, math.max(0.06, math.min(gapPrev, 0.60) * 0.48));
      var enterStart = item.$2 - naturalLead;
      if (i > 0) enterStart = math.max(enterStart, outStarts[i - 1] + outDurs[i - 1]);
      enterStart = math.min(enterStart, item.$2 - 0.05);
      final enterDur = math.min(0.24, math.max(0.05, item.$2 - enterStart));
      final width = MacText.measure(item.$1, font).width;
      final fit = math.min(1.0, (W * 0.82) / math.max(width, 1));
      final dir = (i.isEven ? 1.0 : -1.0) * (i % 4 < 2 ? 1.0 : 0.78);
      words.add(_Word(item.$1, item.$2, item.$3, enterStart, enterDur, outStarts[i], outDurs[i], dir, fit, width));
    }
    final jumps = [for (final r in raw) if (r.$4) r.$2];

    // The flight: cruise, a surge on every word, a jump on every line. Tabulated once.
    final cruise = reduce ? 0.55 : 2.3;
    final wordKick = reduce ? 0.0 : 5.2;
    final jumpKick = reduce ? 1.0 : 40.0;
    const rate = 120.0;
    final t0 = math.min(0.0, (raw.isEmpty ? 0.0 : raw.first.$2) - 2) - 1;
    final t1 = math.max(tl.duration, raw.isEmpty ? 0.0 : raw.last.$3) + 9;
    final count = ((t1 - t0) * rate).ceil() + 2;
    final vel = List<double>.filled(count, cruise);
    void kick(double at, double a0, double a1, double Function(double) k) {
      final i0 = math.max(0, ((at + a0 - t0) * rate).floor());
      final i1 = math.min(count - 1, ((at + a1 - t0) * rate).ceil());
      for (var i = i0; i <= i1; i++) {
        vel[i] += k(t0 + i / rate - at);
      }
    }

    if (wordKick > 0) {
      for (final item in raw) {
        if (!item.$4) kick(item.$2, 0, 3.4, (a) => wordKick * wordSurge(a));
      }
    }
    for (final j in jumps) {
      kick(j, -0.8, 8.5, (a) => jumpKick * jumpSurge(a));
    }
    final dist = List<double>.filled(count, 0);
    for (var i = 1; i < count; i++) {
      dist[i] = dist[i - 1] + (vel[i - 1] + vel[i]) * 0.5 / rate;
    }
    final flight = _Flight(t0, rate, cruise, jumpKick * 0.80, vel, dist);

    final g = SeededRandom(env.seed, 0x48595045);
    var starCount = math.min(980.0, math.max(240.0, W * H / 1250)).toInt();
    if (env.lowPower) starCount = starCount * 11 ~/ 20;
    if (reduce) starCount = starCount * 3 ~/ 5;
    final stars = <_Star>[];
    for (var i = 0; i < starCount; i++) {
      final a = g.range(0, 2 * math.pi);
      final r = 0.24 + 2.9 * math.sqrt(g.unit());
      final kelvin = 2800 * math.pow(26000.0 / 2800, math.pow(g.unit(), 1.35)).toDouble();
      final phase = g.unit();
      final lum = 0.22 + 1.05 * math.pow(g.unit(), 2.6);
      final size = g.range(0.55, 1.45);
      stars.add(_Star(math.cos(a) * r, math.sin(a) * r, phase, kelvin, lum, size));
    }

    final filamentCount = reduce || env.lowPower ? 40 : 84;
    final filaments = <_Filament>[];
    for (var k = 0; k < filamentCount; k++) {
      final angle = 2 * math.pi * k / math.max(filamentCount, 1) + g.range(-0.05, 0.05);
      final radius = 0.85 + 1.9 * math.pow(g.unit(), 0.8);
      final width = 0.010 + 0.034 * math.pow(g.unit(), 1.8);
      final length = 2.5 + 7.0 * g.unit();
      final phases = [g.unit(), g.unit(), g.unit()];
      filaments.add(_Filament(angle, radius, width, length, phases, k % 3));
    }

    final cloudCount = env.lowPower || reduce ? 4 : 7;
    final clouds = <_Cloud>[];
    for (var k = 0; k < cloudCount; k++) {
      final a = 2 * math.pi * (k + g.range(0.1, 0.9)) / cloudCount;
      final r = g.range(3.4, 8.5);
      final puffCount = 6 + (g.unit() * 3).floor();
      final tintBase = k % 3;
      final puffs = <_Puff>[];
      for (var i = 0; i < puffCount; i++) {
        final dark = i >= puffCount - 2 && g.unit() < 0.7;
        final dx = g.range(-1.8, 1.8), dy = g.range(-1.4, 1.4), dz = g.range(-1.5, 1.5);
        final radius = g.range(1.1, 2.8);
        final alpha = dark ? g.range(0.22, 0.42) : g.range(0.05, 0.12);
        final tint = (tintBase + (g.unit() < 0.3 ? 1 : 0)) % 3;
        puffs.add(_Puff(dx, dy, dz, radius, alpha, tint, dark));
      }
      clouds.add(_Cloud(math.cos(a) * r, math.sin(a) * r * 0.8, g.unit(), puffs));
    }

    final moteCount = reduce ? 8 : (env.lowPower ? 12 : 26);
    final motes = <_Mote>[];
    for (var i = 0; i < moteCount; i++) {
      final a = g.range(0, 2 * math.pi), r = 0.05 + 0.42 * math.sqrt(g.unit());
      motes.add(_Mote(math.cos(a) * r, math.sin(a) * r, g.unit(), g.range(0.6, 1.4)));
    }

    final farCount = math.min(420.0, math.max(120.0, W * H / 3600)).toInt();
    final far = <_FarStar>[];
    for (var i = 0; i < farCount; i++) {
      final x = g.range(-0.62, 0.62), y = g.range(-0.62, 0.62);
      final size = 0.35 + 0.9 * math.pow(g.unit(), 3);
      final alpha = 0.10 + 0.42 * math.pow(g.unit(), 2.2);
      final kelvin = 3200 * math.pow(18000.0 / 3200, g.unit()).toDouble();
      far.add(_FarStar(x, y, size, alpha, kelvin));
    }

    return HyperspacePrepared(words, jumps, stars, filaments, clouds, motes, far, flight, font, fontSize, unit, W, H,
        math.max(tl.duration, 1), env.seed);
  }

  /// Speed added by a sung word, `a` seconds after it starts.
  static double wordSurge(double a) => a <= 0 ? 0 : (1 - math.exp(-a / 0.045)) * math.exp(-a / 0.36);

  /// Speed added by a jump (a new line): a half-second stretch, then a lunge that settles.
  static double jumpSurge(double a) {
    final pre = 0.30 * smoothstep(-0.65, 0, a) * (a > 0 ? math.exp(-a / 0.18) : 1);
    if (a <= 0) return pre;
    return pre + (1 - math.exp(-a / 0.05)) * math.exp(-a / 1.0);
  }

  static double _frac(double x) => x - x.floorToDouble();
  static double _outCubic(double x) {
    final u = 1 - clamp01(x);
    return 1 - u * u * u;
  }

  static double _inOutCubic(double x) {
    final u = clamp01(x);
    return u < 0.5 ? 4 * u * u * u : 1 - math.pow(-2 * u + 2, 3) / 2;
  }

  static double _outBack(double x) {
    final u = clamp01(x);
    const s = 1.12;
    final v = u - 1;
    return 1 + v * v * ((s + 1) * v + s);
  }

  static (double, double) _state(double t, HyperspacePrepared p) {
    var pulse = 0.0, turn = 0.0;
    for (final w in p.words) {
      final exitEnd = w.exitStart + w.exitDur;
      if (t < w.enterStart - 0.12 || t > exitEnd + 0.5) continue;
      final enter = clamp01((t - w.enterStart) / math.max(w.enterDur, 0.05));
      final exit = clamp01((t - w.exitStart) / math.max(w.exitDur, 0.05));
      turn += w.turnDir * (0.90 * (1 - _outCubic(enter)) - 0.46 * _inOutCubic(exit));
      final age = t - w.start;
      if (age > -0.08 && age < 1.5) pulse += Attack.light(age, tau: 0.065) * math.exp(-math.max(age, 0) / 0.42);
    }
    return (math.min(pulse, 1.8), turn.clamp(-1.0, 1.0));
  }

  /// The jump flash and the camera's shake envelope at t.
  static (double, double) _jumpLight(double t, HyperspacePrepared p) {
    var flash = 0.0, shake = 0.0;
    for (final j in p.jumps) {
      final a = t - j;
      if (a <= 0 || a >= 2.5) continue;
      flash += Attack.light(a, tau: 0.022) * math.exp(-a / 0.15);
      shake += smoothstep(0, 0.03, a) * math.exp(-a / 0.32);
    }
    return (math.min(flash, 1.0), math.min(shake, 1.0));
  }

  static _Camera _camera(double t, HyperspacePrepared p, MacEnv env, double turn, double shake) {
    final motion = env.reduceMotion ? 0.22 : 1.0;
    final W = p.width, H = p.height;
    final jolt = env.reduceMotion ? 0.0 : shake;
    final nx = (valueNoise(t * 31, p.seed) - 0.5) * 2, ny = (valueNoise(t * 29 + 40, p.seed) - 0.5) * 2;
    final roll = (math.sin(t * 0.23) * 0.034 + math.sin(t * 0.57 + 0.8) * 0.010 + turn * 0.045) * motion +
        jolt * 0.010 * (valueNoise(t * 23 + 80, p.seed) - 0.5);
    final yaw = (math.sin(t * 0.19 + 1.3) * 0.028 - turn * 0.020) * motion;
    final pitch = math.cos(t * 0.17 + 0.4) * 0.018 * motion;
    final top = env.topInset;
    final u = p.unit;
    final cx = W * 0.5 + math.sin(t * 0.16) * W * 0.006 * motion + nx * jolt * 4.5 * u;
    final cy = top + (H - top) * 0.50 + math.cos(t * 0.21) * H * 0.006 * motion + ny * jolt * 3.5 * u;
    final focal = math.min(W, H) * (env.fullScreen ? 0.64 : 0.58);
    final stretchX = math.min(1.46, math.max(1.0, (W / math.max(H, 1)) / 2.2));
    return _Camera(cx, cy, focal, roll, yaw, pitch, stretchX);
  }

  // MARK: - Light

  static const _blackbody = <(double, RGBA)>[
    (1500, RGBA(1.00, 0.43, 0.00)), (2000, RGBA(1.00, 0.54, 0.07)), (2500, RGBA(1.00, 0.62, 0.27)),
    (3000, RGBA(1.00, 0.69, 0.43)), (3500, RGBA(1.00, 0.76, 0.55)), (4000, RGBA(1.00, 0.81, 0.65)),
    (5000, RGBA(1.00, 0.89, 0.81)), (6000, RGBA(1.00, 0.96, 0.93)), (6600, RGBA(1.00, 1.00, 1.00)),
    (8000, RGBA(0.89, 0.91, 1.00)), (10000, RGBA(0.80, 0.86, 1.00)), (15000, RGBA(0.70, 0.80, 1.00)),
    (25000, RGBA(0.64, 0.76, 1.00)), (40000, RGBA(0.61, 0.74, 1.00)),
  ];

  /// sRGB colour of a black body at [kelvin] (interpolated in log T).
  static RGBA blackbody(double kelvin) {
    const table = _blackbody;
    final k = kelvin.clamp(table.first.$1, table.last.$1);
    var i = 0;
    while (i + 2 < table.length && table[i + 1].$1 < k) {
      i++;
    }
    final (k0, c0) = table[i];
    final (k1, c1) = table[i + 1];
    final f = clamp01(math.log(k / k0) / math.log(k1 / k0));
    return c0.mix(c1, f);
  }

  static RGBA starColor(double kelvin, double shift) {
    var c = blackbody(kelvin * shift);
    if (shift > 1) c = c.mix(const RGBA(0.42, 0.60, 1.00), clamp01((shift - 1) * 0.75));
    if (shift < 1) c = c.mix(const RGBA(1.00, 0.30, 0.16), clamp01((1 - shift) * 0.9));
    return c;
  }

  @override
  FrameDemand demand(HyperspacePrepared p, double t, MacEnv env) {
    if (p.words.isEmpty) return const FrameIdle(null);
    final first = p.words.first, last = p.words.last;
    final start = first.enterStart - 0.06;
    final end = last.exitStart + last.exitDur + 0.34;
    if (t < start) return FrameIdle(start);
    if (t > end) return const FrameIdle(null);
    if (env.reduceMotion) return const FrameAnimating(30);
    return FrameAnimating(env.lowPower ? 60 : 120);
  }

  static Paint _plus(Shader shader) => Paint()
    ..blendMode = BlendMode.plus
    ..shader = shader;

  @override
  void paint(Canvas canvas, Size size, HyperspacePrepared p, double t, MacEnv env) {
    final W = size.width, H = size.height;
    if (W <= 1 || H <= 1) return;
    final rect = Offset.zero & size;
    final reduce = env.reduceMotion;
    final pal = _Palette(env);

    final (pulse, turn) = _state(t, p);
    final (flashRaw, shake) = _jumpLight(t, p);
    final flash = reduce ? 0.0 : flashRaw;
    final cam = _camera(t, p, env, turn, shake);
    final vp = cam.vanishing;
    final flightWarp = p.flight.warp(t);
    final dist = p.flight.distance(t);
    final speed = p.flight.velocity(t);
    // Reduce Motion keeps the look of warp as a long exposure of a slow, steady flight.
    final warp = reduce ? 0.26 + 0.20 * flightWarp : flightWarp;
    final dz = reduce ? 1.3 + 0.9 * flightWarp : math.min(11.5, speed * (0.040 + 0.16 * math.pow(warp, 1.2)));

    // 1. Deep space.
    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(Offset(W * 0.1, 0), Offset(W * 0.9, H), [pal.deepA.color, pal.deepB.color, pal.deepC.color],
              const [0, 0.5, 1]));
    _drawSky(canvas, p, cam, t, pal, warp);

    // 2. Nebula clouds sliding past.
    _drawClouds(canvas, p, cam, pal, dist, warp);

    // 3. The throat.
    final minDim = math.min(W, H);
    final throatR = minDim * (0.34 + 0.22 * warp) * 1.9;
    canvas.drawCircle(
        vp,
        throatR,
        _plus(ui.Gradient.radial(vp, throatR, [
          pal.throat.alpha(0.05 + 0.20 * warp + 0.05 * math.min(pulse, 1)).color,
          pal.throat.alpha(0.025 + 0.08 * warp).color,
          pal.throat.alpha(0).color,
        ], const [0, 0.35, 1])));

    // 4. The tunnel of gas at warp.
    if (warp > 0.02 && p.filaments.isNotEmpty) _drawTunnel(canvas, p, cam, t, env, pal, dist, warp, vp);

    // 5. Stars.
    _drawStars(canvas, p, cam, env, warp, dz, dist, vp);

    // 6. The jump.
    _drawJump(canvas, p, t, env, pal, vp, flash);

    // 7. The word.
    _drawWords(canvas, p, t, env, pal, Offset(W / 2, env.topInset + (H - env.topInset) * 0.5), pulse, flash, warp);

    // 8. Dust right at the lens.
    _drawMotes(canvas, p, cam, env, pal, dist, dz, warp);

    // 9. Lens vignette.
    final vr = math.sqrt(W * W + H * H) * 0.56;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(Offset(W / 2, H / 2), vr,
              const [_clear, _clear, Color.fromRGBO(0, 0, 0, 0.26), Color.fromRGBO(0, 0, 0, 0.62)], const [0, 0.42, 0.72, 1]));
  }

  // MARK: - Sky

  void _drawSky(Canvas canvas, HyperspacePrepared p, _Camera cam, double t, _Palette pal, double warp) {
    final W = p.width, H = p.height, u = p.unit;
    final minDim = math.min(W, H);
    for (var i = 0; i < 3; i++) {
      final ph = i * 2.1 + t * 0.010;
      final c = Offset(W * (0.5 + 0.30 * math.cos(ph + 0.4)) + cam.syaw * cam.focal * 2,
          H * (0.5 + 0.26 * math.sin(ph * 0.9 + 1.1)) - cam.sp * cam.focal * 2);
      final r = math.max(W, H) * (0.46 + 0.10 * i);
      final tint = pal.nebula[(i + 1) % 3];
      canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c, r, [tint.alpha(0.050).color, tint.alpha(0.014).color, tint.alpha(0).color], const [0, 0.5, 1]));
    }
    final fade = 1 - 0.55 * warp;
    if (fade <= 0.02) return;
    final paths = List.generate(6, (_) => Path());
    final cr = cam.cr, sr = cam.sr;
    final ox = cam.cx + cam.syaw * cam.focal * cam.stretchX, oy = cam.cy - cam.sp * cam.focal;
    for (final s in p.far) {
      final x0 = s.x * minDim * 2.2, y0 = s.y * minDim * 2.2;
      final x = ox + (x0 * cr - y0 * sr) * cam.stretchX, y = oy + x0 * sr + y0 * cr;
      if (x <= -4 || x >= W + 4 || y <= -4 || y >= H + 4) continue;
      final r = s.size * math.max(u, 0.55);
      final bucket = (s.kelvin < 4500 ? 0 : (s.kelvin < 8000 ? 1 : 2)) + (s.alpha > 0.3 ? 3 : 0);
      paths[bucket].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    }
    final cols = [blackbody(3600), blackbody(6000), blackbody(12000)];
    for (var b = 0; b < 6; b++) {
      canvas.drawPath(paths[b], Paint()..color = cols[b % 3].alpha((b >= 3 ? 0.55 : 0.24) * fade).color);
    }
  }

  // MARK: - Nebula clouds

  void _drawClouds(Canvas canvas, HyperspacePrepared p, _Camera cam, _Palette pal, double dist, double warp) {
    const L = cloudDepth;
    final maxR = math.max(p.width, p.height) * 1.3;
    for (final c in p.clouds) {
      final zc = 1.0 + L * _frac(c.phase - dist / L);
      for (var pass = 0; pass < 2; pass++) {
        for (final puff in c.puffs) {
          if (puff.dark != (pass == 1)) continue;
          final z = zc + puff.dz;
          if (z <= 0.5) continue;
          final q = cam.project(c.x + puff.dx, c.y + puff.dy, z);
          if (q == null) continue;
          final r = math.min(maxR, puff.radius * cam.focal / q.$3);
          final fade = smoothstep(L + 1, L * 0.62, z) * smoothstep(1.0, 5.5, z);
          final a = puff.alpha * fade * (puff.dark ? 1 : 1 + 0.8 * warp);
          if (a <= 0.004 || q.$1 + r * cam.stretchX <= 0 || q.$1 - r * cam.stretchX >= p.width || q.$2 + r <= 0 || q.$2 - r >= p.height) {
            continue;
          }
          final col = puff.dark ? const RGBA(0.003, 0.004, 0.010) : pal.nebula[puff.tint];
          canvas.save();
          canvas.translate(q.$1, q.$2);
          canvas.scale(cam.stretchX, 1);
          final paint = Paint()
            ..shader = ui.Gradient.radial(Offset.zero, r, [col.alpha(a).color, col.alpha(a * 0.45).color, col.alpha(0).color], const [0, 0.5, 1]);
          if (!puff.dark) paint.blendMode = BlendMode.plus;
          canvas.drawCircle(Offset.zero, r, paint);
          canvas.restore();
        }
      }
    }
  }

  // MARK: - Warp tunnel gas

  void _drawTunnel(Canvas canvas, HyperspacePrepared p, _Camera cam, double t, MacEnv env, _Palette pal, double dist, double warp, Offset vp) {
    final level = smoothstep(0.03, 0.55, warp) * (env.reduceMotion ? 0.55 : 1);
    if (level <= 0.004) return;
    final W = p.width, H = p.height;
    final minDim = math.min(W, H), maxDim = math.max(W, H);
    const zMin = 0.9;
    final widths = env.lowPower ? const [1.0, 2.4] : const [1.0, 2.0, 3.6];
    final weights = env.lowPower ? const [1.0, 0.30] : const [1.0, 0.34, 0.13];
    final paths = List.generate(6, (_) => List.generate(widths.length, (_) => Path()));
    final spin = t * 0.10;
    const steps = 7;
    final px = List<double>.filled(steps, 0), py = List<double>.filled(steps, 0), hw = List<double>.filled(steps, 0);
    final nx = List<double>.filled(steps, 0), ny = List<double>.filled(steps, 0);
    for (var fi = 0; fi < p.filaments.length; fi++) {
      final f = p.filaments[fi];
      final span = zFar - zMin + f.length;
      for (var pi = 0; pi < f.phases.length; pi++) {
        final group = f.tint * 2 + ((fi * 7 + pi * 5) % 3 == 0 ? 1 : 0);
        final head = zMin - f.length + span * _frac(f.phases[pi] - dist / span);
        final za = math.max(zMin, head), zb = math.min(zFar, head + f.length);
        if (zb - za <= 0.08) continue;
        var ok = true;
        for (var k = 0; k < steps; k++) {
          final s = k / (steps - 1);
          final z = za * math.pow(zb / za, s);
          final a = f.angle + 0.065 * z + spin;
          final q = cam.project(math.cos(a) * f.radius, math.sin(a) * f.radius, z);
          if (q == null) {
            ok = false;
            break;
          }
          px[k] = q.$1;
          py[k] = q.$2;
          final taper = math.pow(math.sin(math.pi * math.min(1.0, 0.10 + s * 0.90)), 0.8);
          hw[k] = math.min(6.5, f.width * cam.focal / q.$3) * taper;
        }
        if (!ok) continue;
        for (var k = 0; k < steps; k++) {
          final a = math.max(0, k - 1), b = math.min(steps - 1, k + 1);
          final dx = px[b] - px[a], dy = py[b] - py[a];
          final len = math.max(math.sqrt(dx * dx + dy * dy), 0.001);
          nx[k] = -dy / len;
          ny[k] = dx / len;
        }
        for (var wi = 0; wi < widths.length; wi++) {
          final wk = widths[wi];
          final ribbon = paths[group][wi];
          ribbon.moveTo(px[0] + nx[0] * hw[0] * wk, py[0] + ny[0] * hw[0] * wk);
          for (var k = 1; k < steps; k++) {
            ribbon.lineTo(px[k] + nx[k] * hw[k] * wk, py[k] + ny[k] * hw[k] * wk);
          }
          for (var k = steps - 1; k >= 0; k--) {
            ribbon.lineTo(px[k] - nx[k] * hw[k] * wk, py[k] - ny[k] * hw[k] * wk);
          }
          ribbon.close();
        }
      }
    }
    final reach = maxDim * 0.72;
    const blueShift = RGBA(0.62, 0.80, 1.00), redShift = RGBA(1.00, 0.36, 0.42);
    Shader shading(RGBA c, double a) {
      final inner = c.mix(blueShift, 0.55 * warp), outer = c.mix(redShift, 0.45 * warp);
      return ui.Gradient.radial(vp, reach, [
        inner.alpha(0).color,
        inner.alpha(0).color,
        inner.alpha(a * 0.85).color,
        c.alpha(a).color,
        outer.alpha(a * 0.60).color,
        outer.alpha(0).color,
      ], [0, minDim * 0.06 / reach, minDim * 0.26 / reach, minDim * 0.46 / reach, 0.68, 1]);
    }

    const strength = [0.34, 0.22, 0.20];
    for (var g = 0; g < 6; g++) {
      final i = g ~/ 2, boost = g.isOdd ? 1.7 : 0.75;
      for (var wi = widths.length - 1; wi >= 0; wi--) {
        final c = wi == 0 ? pal.gas[i].mix(_white, 0.35) : pal.gas[i];
        canvas.drawPath(paths[g][wi], _plus(shading(c, math.min(0.8, strength[i] * weights[wi] * level * boost))));
      }
    }
    canvas.drawCircle(
        vp,
        reach,
        _plus(ui.Gradient.radial(vp, reach, [pal.gas[0].alpha(0).color, pal.gas[0].alpha(0.09 * level).color, pal.gas[2].alpha(0.04 * level).color, pal.gas[2].alpha(0).color],
            [0, minDim * 0.38 / reach, 0.7, 1])));
  }

  // MARK: - Stars

  static Path _streak(double tx, double ty, double hx, double hy, double tailHalf, double headHalf, [Offset o = Offset.zero]) {
    final dx = hx - tx, dy = hy - ty;
    final len = math.max(math.sqrt(dx * dx + dy * dy), 0.001);
    final ux = dx / len, uy = dy / len;
    final nx = -uy, ny = ux;
    tx += o.dx;
    ty += o.dy;
    hx += o.dx;
    hy += o.dy;
    return Path()
      ..moveTo(tx + nx * tailHalf - ux * tailHalf, ty + ny * tailHalf - uy * tailHalf)
      ..lineTo(hx + nx * headHalf, hy + ny * headHalf)
      ..quadraticBezierTo(hx + (nx + ux) * headHalf, hy + (ny + uy) * headHalf, hx + ux * headHalf, hy + uy * headHalf)
      ..quadraticBezierTo(hx + (ux - nx) * headHalf, hy + (uy - ny) * headHalf, hx - nx * headHalf, hy - ny * headHalf)
      ..lineTo(tx - nx * tailHalf - ux * tailHalf, ty - ny * tailHalf - uy * tailHalf)
      ..close();
  }

  void _drawStars(Canvas canvas, HyperspacePrepared p, _Camera cam, MacEnv env, double warp, double dz, double dist, Offset vp) {
    final W = p.width, H = p.height;
    final uu = math.max(p.unit, 0.5);
    final reduce = env.reduceMotion;
    const L = zFar - zNear;
    final beta = reduce ? 0.0 : 0.85 * warp;
    final maxDim = math.max(W, H);
    final fringeOn = !env.lowPower && !reduce;
    const margin = 60.0;
    const buckets = 8;
    final small = List.generate(buckets * 2, (_) => Path());
    final smallCol = [for (var b = 0; b < buckets; b++) blackbody(2000 * math.pow(30000.0 / 2000, (b + 0.5) / buckets).toDouble())];

    for (final s in p.stars) {
      final z = zNear + L * _frac(s.phase - dist / L);
      final head = cam.project(s.x, s.y, z);
      if (head == null) continue;
      final zt = math.min(zFar, z + dz);
      final tail = cam.project(s.x, s.y, zt);
      if (tail == null) continue;
      final (hx, hy, _) = head;
      final (tx, ty, _) = tail;
      if ((hx < -margin && tx < -margin) || (hx > W + margin && tx > W + margin) || (hy < -margin && ty < -margin) || (hy > H + margin && ty > H + margin)) {
        continue;
      }
      final fadeIn = smoothstep(zFar, zFar * 0.64, z);
      final cosT = z / math.sqrt(s.x * s.x + s.y * s.y + z * z);
      final shift = math.exp(beta * 4.0 * (cosT - 0.80));
      final beam = math.pow(shift, 1.5);
      final intensity = s.lum * math.min(3.4, math.pow(2.6 / z, 1.25)) * fadeIn * beam;
      final a = math.min(1.0, intensity * 0.62);
      if (a <= 0.012) continue;
      final len = math.sqrt((hx - tx) * (hx - tx) + (hy - ty) * (hy - ty));
      final hw = math.min(5.2 * uu, s.size * uu * (0.42 + 1.9 * math.min(1.0, 1.5 / z)) * (0.8 + 0.4 * a));

      if (a < 0.30 && hw < 1.1 * uu) {
        final kObs = s.kelvin * shift;
        final b = math.min(buckets - 1, math.max(0, (math.log(kObs / 2000) / math.log(15.0) * buckets).floor()));
        small[b + (a > 0.12 ? buckets : 0)]
          ..moveTo(tx, ty)
          ..lineTo(hx + (len < 0.8 ? 0.8 : 0), hy);
        continue;
      }

      final col = starColor(s.kelvin, shift);
      final dx = len > 0.01 ? (hx - tx) / len : 0.0, dy = len > 0.01 ? (hy - ty) / len : 0.0;
      final tip = Offset(hx + dx * hw, hy + dy * hw);
      final tailPt = Offset(tx, ty);
      final body = _streak(tx, ty, hx, hy, hw * 0.16, hw);
      canvas.drawPath(
          body,
          _plus(ui.Gradient.linear(tailPt, tip, [col.alpha(0).color, col.alpha(a * 0.16).color, col.alpha(a * 0.55).color, col.alpha(a).color],
              const [0, 0.45, 0.82, 1])));

      final rx = hx - vp.dx, ry = hy - vp.dy;
      final rl = math.sqrt(rx * rx + ry * ry);
      final rn = rl / (maxDim * 0.5);
      if (fringeOn && a > 0.25 && rn > 0.38 && len > 3) {
        final ca = (rn - 0.30) * 3.2 * uu;
        final ox = rx / math.max(rl, 1) * ca, oy = ry / math.max(rl, 1) * ca;
        for (final (sign, tint) in const [(1.0, RGBA(1.0, 0.22, 0.10)), (-1.0, RGBA(0.18, 0.36, 1.0))]) {
          final o = Offset(ox * sign, oy * sign);
          canvas.drawPath(_streak(tx, ty, hx, hy, hw * 0.16, hw, o),
              _plus(ui.Gradient.linear(tailPt + o, tip + o, [tint.alpha(0).color, tint.alpha(0).color, tint.alpha(a * 0.34).color], const [0, 0.3, 1])));
        }
      }

      if (a <= 0.18) continue;
      final coreCol = col.mix(_white, 0.72);
      canvas.drawPath(_streak(tx, ty, hx, hy, hw * 0.05, hw * 0.42),
          _plus(ui.Gradient.linear(tailPt, tip, [coreCol.alpha(0).color, coreCol.alpha(0).color, coreCol.alpha(math.min(1.0, a * 1.15)).color], const [0, 0.25, 1])));

      if (a > 0.40) {
        final gr = hw * (3.2 + 4.0 * a);
        final hp = Offset(hx, hy);
        canvas.drawCircle(hp, gr, _plus(ui.Gradient.radial(hp, gr, [col.alpha(0.30 * a).color, col.alpha(0.08 * a).color, col.alpha(0).color], const [0, 0.5, 1])));
      }
    }
    for (var b = 0; b < buckets * 2; b++) {
      final hi = b >= buckets;
      canvas.drawPath(
          small[b],
          macStroke(smallCol[b % buckets].alpha(hi ? 0.42 : 0.20).color, (hi ? 1.05 : 0.8) * uu, cap: StrokeCap.round)..blendMode = BlendMode.plus);
    }
  }

  // MARK: - Dust at the lens

  void _drawMotes(Canvas canvas, HyperspacePrepared p, _Camera cam, MacEnv env, _Palette pal, double dist, double streak, double warp) {
    const L = moteDepth - zNear;
    final uu = math.max(p.unit, 0.5);
    final dz = math.min(1.6, streak);
    final col = pal.throat.mix(const RGBA(1, 0.9, 0.8), 0.4);
    for (final m in p.motes) {
      final z = zNear + L * _frac(m.phase - dist / L);
      final head = cam.project(m.x, m.y, z), tail = cam.project(m.x, m.y, math.min(moteDepth, z + dz));
      if (head == null || tail == null) continue;
      if (head.$1 <= -200 || head.$1 >= p.width + 200 || head.$2 <= -200 || head.$2 >= p.height + 200) continue;
      final a = 0.10 * smoothstep(moteDepth, moteDepth * 0.6, z) * smoothstep(0.08, 0.35, z) * (0.7 + 0.6 * warp);
      if (a <= 0.004) continue;
      final hw = math.min(26.0, m.size * uu * 2.2 / math.max(z, 0.1));
      canvas.drawPath(_streak(tail.$1, tail.$2, head.$1, head.$2, hw * 0.6, hw),
          _plus(ui.Gradient.linear(Offset(tail.$1, tail.$2), Offset(head.$1, head.$2), [col.alpha(0).color, col.alpha(a).color])));
    }
  }

  // MARK: - The jump

  void _drawJump(Canvas canvas, HyperspacePrepared p, double t, MacEnv env, _Palette pal, Offset vp, double flash) {
    if (env.reduceMotion) return;
    final W = p.width, H = p.height, u = math.max(p.unit, 0.5);
    final maxDim = math.max(W, H), minDim = math.min(W, H);
    if (flash > 0.004) {
      final r = maxDim * 0.85;
      canvas.drawRect(
          Rect.fromLTWH(0, 0, W, H),
          _plus(ui.Gradient.radial(vp, r, [
            pal.flash.alpha(0.60 * flash).color,
            pal.flash.alpha(0.24 * flash).color,
            pal.throat.alpha(0.07 * flash).color,
            pal.throat.alpha(0).color,
          ], const [0, 0.12, 0.38, 1])));
      final half = maxDim * (0.20 + 0.32 * math.sqrt(flash));
      final l = Offset(vp.dx - half, vp.dy), r2 = Offset(vp.dx + half, vp.dy);
      for (final (width, alpha) in const [(9.0, 0.10), (2.6, 0.42), (1.0, 0.70)]) {
        canvas.drawLine(
            l,
            r2,
            macStroke(_clear, width * u, cap: StrokeCap.round)
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.linear(l, r2, [
                pal.throat.alpha(0).color,
                pal.throat.alpha(alpha * flash * 0.6).color,
                pal.flash.alpha(alpha * flash).color,
                pal.throat.alpha(alpha * flash * 0.6).color,
                pal.throat.alpha(0).color,
              ], const [0, 0.25, 0.5, 0.75, 1]));
      }
    }
    final stretch = math.min(1.46, math.max(1.0, (W / math.max(H, 1)) / 2.2));
    for (final j in p.jumps) {
      final a = t - j;
      if (a <= 0 || a >= 1.25) continue;
      final prog = _outCubic(a / 1.25);
      final fade = smoothstep(0, 0.04, a) * (1 - smoothstep(0.10, 1.25, a));
      if (fade <= 0.004) continue;
      final r = minDim * 0.12 + prog * maxDim * 0.62;
      final band = math.min(0.42, (0.04 + 0.12 * prog) * maxDim / r);
      final edge = 1.6 * u / r;
      final outer = 1 + 2.5 * edge;
      const red = RGBA(1.0, 0.36, 0.24), blue = RGBA(0.30, 0.52, 1.0);
      final raw = <(RGBA, double)>[
        (pal.throat.alpha(0), 0),
        (pal.throat.alpha(0), math.max(0.0, 1 - band)),
        (pal.throat.alpha(0.026 * fade), 1 - band * 0.40),
        (pal.throat.alpha(0.040 * fade), 1 - edge * 6),
        (blue.alpha(0.18 * fade), 1 - edge * 2.0),
        (pal.flash.alpha(0.34 * fade), 1 - edge * 0.5),
        (red.alpha(0.18 * fade), 1 + edge * 1.0),
        (red.alpha(0), outer),
      ];
      canvas.save();
      canvas.translate(vp.dx, vp.dy);
      canvas.scale(stretch, 1);
      canvas.drawCircle(Offset.zero, r * outer,
          _plus(ui.Gradient.radial(Offset.zero, r * outer, [for (final s in raw) s.$1.color], [for (final s in raw) math.min(s.$2 / outer, 1.0)])));
      canvas.restore();
    }
  }

  // MARK: - The word

  /// Alpha in 1/64 steps, so cached text painters (whose paint is baked in) stay few.
  static double _q(double a) => (a.clamp(0.0, 1.0) * 64).roundToDouble() / 64;

  /// SwiftUI's `.blur(radius:)` as a Gaussian sigma.
  static double _sigma(double radius) => radius;

  void _blurredText(Canvas canvas, String text, MacFont font, RGBA c, double radius, {bool plus = false}) {
    final a = _q(c.a);
    if (a <= 0) return;
    final col = RGBA(c.r, c.g, c.b, a).color;
    final s = (_sigma(radius) * 2).roundToDouble() / 2;
    final paint = Paint()
      ..color = col
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, s);
    if (plus) paint.blendMode = BlendMode.plus;
    MacText.drawWith(canvas, text, font, paint, 'hsb|${col.toARGB32()}|$s|$plus', Offset.zero);
  }

  void _plainText(Canvas canvas, String text, MacFont font, RGBA c, {bool plus = false}) {
    final a = _q(c.a);
    if (a <= 0) return;
    final col = RGBA(c.r, c.g, c.b, a).color;
    if (!plus) {
      MacText.draw(canvas, text, font, col, Offset.zero);
      return;
    }
    MacText.drawWith(canvas, text, font, Paint()
      ..color = col
      ..blendMode = BlendMode.plus, 'hsp|${col.toARGB32()}', Offset.zero);
  }

  void _drawWords(Canvas canvas, HyperspacePrepared p, double t, MacEnv env, _Palette pal, Offset center, double pulse, double flash, double warp) {
    final fs = p.fontSize;
    final reduce = env.reduceMotion;
    final motion = reduce ? 0.25 : 1.0;
    for (final w in p.words) {
      if (t < w.enterStart - 0.02 || t > w.exitStart + w.exitDur + 0.02) continue;
      final enter = clamp01((t - w.enterStart) / math.max(w.enterDur, 0.05));
      final exit = clamp01((t - w.exitStart) / math.max(w.exitDur, 0.05));
      final alpha = (0.55 + 0.45 * smoothstep(0.0, 0.5, enter)) * (1 - smoothstep(0.10, 0.92, exit));
      if (alpha <= 0.004) continue;
      final enterEase = _outCubic(enter), exitEase = _inOutCubic(exit);
      final lit = smoothstep(-0.05, 0.12, t - w.start);
      final hold = clamp01((t - w.start) / math.max(w.exitStart - w.start, 0.2));
      final scale = w.fit * ((0.56 + 0.44 * _outBack(enter)) * (1 + 0.018 * hold * motion) + (reduce ? 0.04 : 0.62) * exitEase * exitEase);
      final roll = w.turnDir * (0.060 * (1 - enterEase) - 0.030 * exitEase) * motion;
      final wc = Offset(center.dx, center.dy + (1 - enterEase) * fs * 0.05 * motion);

      canvas.save();
      canvas.translate(wc.dx, wc.dy);
      canvas.rotate(roll);
      canvas.scale(scale);

      // The word blocks the light behind it: a soft occlusion shadow, not a plate.
      _blurredText(canvas, w.text, p.font, RGBA(0.0, 0.004, 0.012, 0.70 * alpha), fs * 0.12);

      // Zoom smear while it rushes in or out.
      final dash = math.max(1 - enterEase, exitEase);
      if (!reduce && dash > 0.02) {
        for (var k = 1; k <= 4; k++) {
          final back = 1 - k * (exit > 0 ? 0.10 : 0.075) * dash;
          canvas.save();
          canvas.scale(back);
          _plainText(canvas, w.text, p.font, pal.glow.alpha(alpha * 0.20 * dash * (1 - k / 5.5)), plus: true);
          canvas.restore();
        }
      }

      // Bloom: a wide faint halo from the throat's light and a tighter one from the letters.
      final glowA = (0.42 + 0.30 * lit + 0.25 * math.min(pulse, 1) + 0.35 * flash) * alpha;
      _blurredText(canvas, w.text, p.font, pal.throat.alpha(math.min(1.0, glowA * 0.30)), fs * 0.55);
      _blurredText(canvas, w.text, p.font, pal.glow.alpha(math.min(1.0, glowA * 0.62)), fs * (0.13 + 0.05 * lit + 0.06 * flash));

      final face = _white.mix(env.colors.text.alpha(1), 0.12).mix(pal.throat, 0.05 * (1 - lit) + 0.10 * warp);
      final faceA = alpha * (0.86 + 0.14 * lit);
      // At speed the lens splits the word into its colours (red image outward, blue inward).
      final split = reduce ? 0.0 : dash * dash * 0.016 + 0.004 * flash;
      if (split > 0.0015) {
        for (final (k, ch) in [(1.0, RGBA(face.r, 0, 0)), (0.0, RGBA(0, face.g, 0)), (-1.0, RGBA(0, 0, face.b))]) {
          canvas.save();
          canvas.scale(1 + k * split);
          _plainText(canvas, w.text, p.font, ch.alpha(faceA), plus: true);
          canvas.restore();
        }
      } else {
        _plainText(canvas, w.text, p.font, face.alpha(faceA));
      }
      canvas.restore();
    }
  }
}
