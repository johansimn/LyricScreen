import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import 'fx_kit.dart';
import 'glyph_fx.dart' show fxFromRgba;
import 'mac_kit.dart';

/// Fireworks: a show over a city harbour at night, as a camera across the water films it. Every
/// word is a shell. A comet climbs from a barge with a flickering, sparkling tail and breaks at
/// the word in one of nine classic patterns: peony, chrysanthemum, willow, brocade, palm, ring,
/// crossette, crackle or strobe. Its stars fly out on ballistic paths with drag and gravity and
/// burn white-hot, then in colour, then flicker out as embers; charcoal stars leave hanging
/// trails of glitter. The word catches fire from the break outward and burns like lancework in
/// the shell's colour: it blazes white where it is sung while a gerb spits sparks at the karaoke
/// edge, smoke curls up off it, and when the line is over its letters flare, drip embers and
/// burn out. Each break flashes on the sky, the skyline and the water (light falling off with
/// distance, a glitter path of reflections under it) and leaves smoke that drifts on the wind and
/// glows in the colour of every later burst near it. Shell colours are real pyrotechnic hues,
/// fired mostly in the album's own; its tones tint the night and the city's light.
///
/// Flutter twin of the macOS `FireworksStyle`: the same shells, timings, palette, smoke and
/// backdrop. Words are text (the Mac fills glyph outlines; a gradient word is its text masked by
/// the gradient in a small layer), their glow is the text blurred, and the points on the letters
/// come from [GlyphSampler]. Sparks are batched by colour, alpha level and width into a few
/// `drawRawPoints` calls, the glow and smoke sprites are atlases drawn with `drawAtlas`, and the
/// sky, the city and its facade-light mask are baked once per canvas and colours.
class FireworksStyle extends MacStyle<FireworksPrepared> {
  const FireworksStyle();

  @override
  String get id => 'fireworks';

  // Timing (seconds).
  static const climb = 0.62; // comet flight
  static const burstLead = 0.30; // a word bursts this long before it is sung
  static const launchLead = climb + burstLead;
  static const pushTime = 0.55; // an old line glides up out of the way of the next one
  static const hold = 1.6; // a line stays this long after its last word when nothing follows
  static const breakSpread = 0.34; // its letters burn out left to right over this
  static const burnOut = 0.42; // a letter dims through orange to nothing over this
  static const igniteSpan = 0.13; // the last letter of a word catches fire this long after the burst
  static const shutter = 0.045; // motion blur of a moving star (a camera at about 1/25 s)
  static const smokeLife = 9.0;
  static const levels = 6;

  // MARK: - Prepare

  @override
  FireworksPrepared prepare(MacTimeline tl, MacEnv env) {
    final layout = EffectLayout.build(tl, env, const FxOptions(baseSize: 76, wrap: 0.76, lineSpacing: 1.22, weight: FontWeight.w800));
    final W = layout.W, H = layout.H, u = layout.unit, fs = layout.fontSize;
    final full = env.fullScreen;
    final top = env.topInset;
    final horizon = (H * (full ? 0.845 : 0.885)).roundToDouble();
    final cityMax = H * (full ? 0.15 : 0.105);
    final cy = top + (horizon - cityMax * 0.35 - top) * 0.5;
    final geo = FwGeo(W, H, top, horizon, horizon - cityMax, cy, u, fs, full);
    final rm = env.reduceMotion, low = env.lowPower;
    final theme = _Theme(env);
    final P = theme.palette.length;
    final colors = [...theme.palette, const RGBA(1, 0.97, 0.92), theme.gold, theme.silver, const RGBA(1.0, 0.40, 0.10)];
    final white = P, gold = P + 1, silver = P + 2;
    var ink = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b);
    if (ink.luminance < 0.5) ink = const RGBA(1, 1, 1);
    final lh = layout.lineHeight;
    final src = layout.lines;

    // Pass 1: when each line arrives and when it burns out.
    final launches = [for (final l in src) (l.words.isNotEmpty ? l.words.first.start : l.start) - (rm ? 0.5 : launchLead)];
    final exits = <double>[];
    final broken = <double>[];
    for (var li = 0; li < src.length; li++) {
      final l = src[li];
      final next = li + 1 < src.length ? launches[li + 1] : double.infinity;
      final e = math.max(l.lastWordEnd + 0.1, math.min(l.lastWordEnd + hold, next - (rm ? 0.25 : 0.36)));
      exits.add(e);
      broken.add(e + (rm ? 0.4 : breakSpread + 0.06 + burnOut));
    }
    // Pass 2: a line whose letters would still burn where the next line's words break glides up
    // out of their way (and the lines above it with it).
    final extents = [
      for (final l in src)
        (
          l.words.isEmpty ? W / 2 : l.words.map((w) => W / 2 + w.x).reduce(math.min),
          l.words.isEmpty ? W / 2 : l.words.map((w) => W / 2 + w.x + w.width).reduce(math.max),
        ),
    ];
    double goneAt(int li, double x) {
      final (a, b) = extents[li];
      return exits[li] + breakSpread * clamp01((x - a) / math.max(b - a, 1)) + 0.06 + burnOut * 0.7;
    }

    final pushes = [for (var i = 0; i < src.length; i++) <FwPush>[]];
    if (!rm) {
      for (var li = src.length - 1; li >= 0; li--) {
        for (var j = li + 1; j < math.min(li + 4, src.length); j++) {
          var clash = false;
          if (j == li + 1) {
            for (final w in src[j].words) {
              final x0 = W / 2 + w.x - fs * 0.4, x1 = W / 2 + w.x + w.width + fs * 0.4;
              if (!(x1 > extents[li].$1 && x0 < extents[li].$2)) continue;
              if (goneAt(li, x1) > w.start - burstLead + 0.05) {
                clash = true;
                break;
              }
            }
          } else {
            clash = pushes[j - 1].any((p) => (p.at - (launches[j] - 0.05)).abs() < 1e-9) && broken[li] > launches[j] - 0.05;
          }
          if (!clash) break;
          final by = (src[j - 1].rows + src[j].rows) / 2 * lh * 1.02;
          pushes[li].add(FwPush(launches[j] - 0.05, by));
        }
      }
    }

    // Pass 3: words, shells and smoke.
    final rng = SeededRandom(env.seed, 0xF1BE0F0E);
    var lastColor = -1, lastKind = -1;
    var lastBurst = double.negativeInfinity;
    final lines = <FwLine>[];
    final puffs = <FwPuff>[];
    final windSign = rng.unit() < 0.65 ? 1.0 : -1.0;
    final wind = (windSign * fs * rng.range(0.16, 0.30), -fs * 0.05);
    for (var li = 0; li < src.length; li++) {
      final l = src[li];
      final placed = <(EWord, Offset)>[];
      var minX = double.infinity, maxX = double.negativeInfinity;
      var minY = double.infinity, maxY = double.negativeInfinity;
      for (final w in l.words) {
        if (!(w.width > 0.5)) continue;
        final o = layout.origin(l, w, W / 2, cy);
        placed.add((w, o));
        minX = math.min(minX, o.dx);
        maxX = math.max(maxX, o.dx + w.width);
        minY = math.min(minY, o.dy - fs * 0.62);
        maxY = math.max(maxY, o.dy + fs * 0.62);
      }
      final span = math.max(maxX - minX, 1.0);
      final words = <FwWord>[];
      var lastEvent = exits[li] + breakSpread + 0.3 + burnOut + 1.4;
      for (var k = 0; k < placed.length; k++) {
        final (w, o) = placed[k];
        final burst = w.start - burstLead;
        final lift = _lift(pushes[li], burst);
        final centre = Offset(o.dx + w.width / 2, o.dy - lift);
        // Quick successions fire smaller, rounder shells so the sky never fills up; held words and
        // the last word of a line get the big hanging effects.
        final gap = burst - lastBurst;
        lastBurst = burst;
        final busy = math.min(math.max(gap / 0.55, 0.55), 1.0);
        final big = k == placed.length - 1 || w.end - w.start > 0.75;
        var kind = _pickKind(rng.unit(), busy, big);
        if (kind.index == lastKind) kind = _pickKind(rng.unit(), busy, big);
        if (kind.index == lastKind) kind = FwKind.values[(kind.index + 1) % 2];
        lastKind = kind.index;
        var c = theme.pick(rng.unit());
        if (c == lastColor) c = theme.pick(rng.unit());
        if (c == lastColor) c = (c + 1) % P;
        lastColor = c;
        final metal = rng.unit() < theme.silverChance ? silver : gold;
        final mix = rng.unit();
        final color = switch (kind) {
          FwKind.willow || FwKind.brocade || FwKind.crackle => metal,
          FwKind.strobe => silver,
          FwKind.palm => mix < 0.5 ? metal : c,
          FwKind.crossette => mix < 0.4 ? metal : c,
          _ => c,
        };
        final kp = _params(kind);
        final reach = math.max(w.width * 0.5 + fs * 1.8, fs * 2.9) * (0.74 + 0.26 * busy) * (full ? 1.3 : 1) * kp.reach;
        final side = rng.range(-1, 1);
        final fromX = math.min(math.max(centre.dx + (W / 2 - centre.dx) * 0.3 + side * W * 0.08, W * 0.05), W * 0.95);
        final count = math.max(6, (kp.count * (low ? 0.45 : 1) * (full ? 1.12 : 1) * (0.55 + 0.45 * busy)).round());
        final pr = rng.unit();
        var pistil = (kind == FwKind.peony || kind == FwKind.ring) && !low && busy >= 0.8 && pr < 0.45 ? 22 : 0;
        var pc = rng.unit() < 0.5 ? white : (c + 3) % P;
        // Gold and silver effects carry a heart in the word's colour.
        if (color >= P && !low) {
          pistil = 20;
          pc = c;
        }
        final spin = rng.range(0, 6.283);
        final squash = rng.range(0.30, 0.55), roll = rng.range(-0.5, 0.5);
        final lifeScale = rng.range(0.92, 1.10);
        final life = kp.life * lifeScale;
        var spanT = life * 1.16 + kp.trail + 0.1;
        if (kind == FwKind.crossette) spanT += 0.95;
        if (kind == FwKind.crackle) spanT += 0.5;
        final shell = FwShell(
          kind: kind,
          launch: burst - climb,
          burst: burst,
          from: Offset(fromX, horizon + 1 * u),
          at: centre,
          reach: reach,
          count: count,
          pistil: pistil,
          color: color,
          pistilColor: pc,
          salt: li * 64 + k,
          spin: spin,
          ring: squash,
          roll: roll,
          life: life,
          drag: kp.drag,
          gravity: kp.gravity * fs,
          power: kp.power,
          span: spanT,
        );
        lastEvent = math.max(lastEvent, burst + spanT);

        // Per letter: when it burns out.
        final breakAt = <double>[];
        for (final L in w.letters) {
          final fx = (o.dx + L.mid - minX) / span;
          final row = w.row / math.max(l.rows, 1);
          final jitter = rng.range(0, 0.05);
          breakAt.add(rm ? exits[li] : exits[li] + breakSpread * fx + 0.06 * row + jitter);
        }
        final word = FwWord(w.text, w.start, w.end, o, w.width, w.letters, breakAt, c, shell, rng.range(0, 6.283), li * 131 + k);
        words.add(word);
        if (!rm) _smoke(word, (at) => _lift(pushes[li], at), geo, low, env.seed, puffs);
      }
      final rect = minX.isFinite ? Rect.fromLTRB(minX, minY, maxX, maxY).inflate(fs * 0.9) : Rect.zero;
      final launch = words.isEmpty ? launches[li] : words.map((w) => w.shell.launch).reduce(math.min);
      lines.add(FwLine(words, rm ? launches[li] : launch, exits[li], rm ? broken[li] + 0.05 : lastEvent, pushes[li], rect));
    }
    puffs.sort((a, b) => a.born.compareTo(b.born));
    final spans = <(double, double)>[];
    for (final pf in puffs) {
      final a = pf.born, b = pf.born + pf.life;
      if (spans.isNotEmpty && a <= spans.last.$2 + 0.05) {
        spans[spans.length - 1] = (spans.last.$1, math.max(spans.last.$2, b));
      } else {
        spans.add((a, b));
      }
    }

    // Backdrop.
    final tint = _SkyTint(env);
    final scale = math.min(2.0, 3400.0 / math.max(math.max(W, H), 1));
    final (sky, _) = _bitmap(Rect.fromLTWH(0, 0, W, H), scale, (cg) => _paintSky(cg, geo, tint));
    final frontTop = (geo.cityTop - cityMax * 0.45).floorToDouble();
    final frontArea = Rect.fromLTWH(0, frontTop, W, H - frontTop);
    final (front, frontRect) = _bitmap(frontArea, scale, (cg) => _paintCity(cg, geo, tint, false));
    final facade = rm ? null : _bitmap(frontArea, math.min(scale, 1), (cg) => _paintCity(cg, geo, tint, true)).$1;
    final halo = rm ? null : _haloSprite();
    final smoke = rm ? null : _smokeAtlas();

    return FireworksPrepared._(
      layout: layout,
      lines: lines,
      colors: colors,
      P: P,
      ink: ink,
      sky: sky,
      front: front,
      frontRect: frontRect,
      facade: facade,
      halo: halo,
      smoke: smoke,
      puffs: puffs,
      maxPuffLife: puffs.isEmpty ? 0 : puffs.map((p) => p.life).reduce(math.max),
      smokeSpans: spans,
      ambient: tint.cityGlow,
      wind: wind,
      night: tint.zenith,
      geo: geo,
      seed: env.seed,
    );
  }

  static int _letterIndex(List<FxLetter> letters, double x) {
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < letters.length; i++) {
      final L = letters[i];
      if (x >= L.x0 && x <= L.x1) return i;
      final d = math.min((x - L.x0).abs(), (x - L.x1).abs());
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  /// Which kind of shell to fire.
  static FwKind _pickKind(double r, double busy, bool big) {
    final w = busy < 0.8 ? [0.40, 0.30, 0.0, 0.0, 0.0, 0.12, 0.0, 0.18, 0.0] : [0.17, 0.16, 0.11, 0.10, 0.09, 0.10, 0.10, 0.09, 0.08];
    if (big && busy >= 0.8) {
      w[2] *= 2.6;
      w[3] *= 2.2;
      w[4] *= 2.0;
    }
    final total = w.reduce((a, b) => a + b);
    var acc = 0.0;
    for (var i = 0; i < w.length; i++) {
      acc += w[i] / total;
      if (r < acc) return FwKind.values[i];
    }
    return FwKind.peony;
  }

  /// The smoke a shell and its word leave: a cloud where it breaks, wisps along the comet's
  /// climb, smoke curling up off the burning letters and a last puff when they burn out.
  static void _smoke(FwWord w, double Function(double) lift, FwGeo g, bool low, int seed, List<FwPuff> puffs) {
    final s = w.shell, fs = g.fs;
    final kp = _params(s.kind);
    final heavy = s.kind == FwKind.willow || s.kind == FwKind.brocade || s.kind == FwKind.palm;
    // The break: a cloud about as wide as the shell, filling in as its stars burn.
    final nb = low ? 2 : (heavy ? 6 : 4);
    for (var j = 0; j < nb; j++) {
      final (a, b, c) = hash3(s.salt, j, 61, seed);
      final (d, e, f) = hash3(s.salt, j, 62, seed);
      final ang = a * 2 * math.pi, rad = s.reach * (0.12 + 0.36 * math.sqrt(b));
      final born = s.burst + 0.12 + 0.5 * c * math.min(1, kp.life / 1.7);
      final sag = heavy ? s.gravity / s.drag * 0.5 * (j % 2) : 0.0;
      puffs.add(FwPuff(
        born: born,
        life: (low ? 5.5 : smokeLife) * (0.75 + 0.45 * d),
        x: s.at.dx + math.cos(ang) * rad,
        y: s.at.dy + math.sin(ang) * rad * 0.8 + sag,
        vx: math.cos(ang) * fs * 0.5,
        vy: math.sin(ang) * fs * 0.4,
        rise: fs * 0.04,
        size: s.reach * (0.62 + 0.42 * e),
        grow: 0.55 + 0.35 * f,
        density: (heavy ? 0.26 : 0.2) * (0.75 + 0.5 * e),
        sprite: (d * 4).toInt() % 4,
        rot: f * 6.283,
        turn: (e - 0.5) * 0.12,
      ));
    }
    // The comet's climb.
    if (!low) {
      for (var j = 0; j < 2; j++) {
        final (a, b, c) = hash3(s.salt, j, 63, seed);
        final q = 0.3 + 0.35 * j + 0.1 * a;
        final pt = _rocket(s, q * climb);
        puffs.add(FwPuff(
          born: s.launch + q * climb,
          life: 3.2 + 1.2 * b,
          x: pt.dx,
          y: pt.dy,
          vx: 0,
          vy: 0,
          rise: fs * 0.08,
          size: fs * (0.55 + 0.25 * c),
          grow: 1.1,
          density: 0.13,
          sprite: (j + (c * 4).toInt()) % 4,
          rot: a * 6.283,
          turn: 0.08,
        ));
      }
    }
    // Smoke curling up off the burning letters, lit by them.
    if (low || w.breakAt.isEmpty) return;
    final lastBreak = w.breakAt.reduce(math.max);
    final from = s.burst + 0.35, to = lastBreak + 0.2;
    final n = math.min(4, math.max(1, ((to - from) / 0.95).toInt()));
    for (var j = 0; j < n; j++) {
      final (a, b, c) = hash3(w.salt, j, 64, seed);
      final born = from + (to - from) * (j + 0.3 + 0.4 * a) / n;
      final x = w.origin.dx + w.width * (0.15 + 0.7 * b);
      final y = w.origin.dy - lift(born) - fs * 0.45;
      puffs.add(FwPuff(
        born: born,
        life: 3.4 + 1.2 * c,
        x: x,
        y: y,
        vx: (a - 0.5) * fs * 0.3,
        vy: -fs * 0.2,
        rise: fs * 0.42,
        size: fs * (0.85 + 0.4 * c),
        grow: 0.9,
        density: 0.15,
        sprite: (j + (b * 4).toInt()) % 4,
        rot: c * 6.283,
        turn: (a - 0.5) * 0.2,
      ));
    }
    // The last puff as the word burns out.
    final (a, b, c) = hash3(w.salt, 9, 64, seed);
    final mid = w.breakAt.reduce((x, y) => x + y) / math.max(w.breakAt.length, 1);
    puffs.add(FwPuff(
      born: mid + 0.08,
      life: 4.2 + 1.2 * c,
      x: w.origin.dx + w.width * (0.3 + 0.4 * a),
      y: w.origin.dy - lift(mid) - fs * 0.15,
      vx: 0,
      vy: -fs * 0.15,
      rise: fs * 0.3,
      size: math.max(fs * 1.1, w.width * 0.55),
      grow: 0.8,
      density: 0.16 + 0.05 * b,
      sprite: (b * 4).toInt() % 4,
      rot: a * 6.283,
      turn: 0.06,
    ));
  }

  static double _lift(List<FwPush> pushes, double t) {
    var y = 0.0;
    for (final p in pushes) {
      if (t > p.at) y += p.by * Ease.inOutCubic((t - p.at) / pushTime);
    }
    return y;
  }

  // MARK: - Demand

  @override
  FrameDemand demand(FireworksPrepared p, double t, MacEnv env) {
    if (p.lines.isEmpty) return const FrameIdle(null);
    var next = double.infinity;
    for (final l in p.lines) {
      if (t < l.launch - 0.02) {
        next = math.min(next, l.launch - 0.02);
        continue;
      }
      if (t <= l.gone) {
        if (env.reduceMotion) return const FrameAnimating(30);
        return FrameAnimating(env.lowPower ? 60 : 120);
      }
    }
    // Smoke drifting on the wind: slow, so a calm rate keeps it smooth.
    for (final s in p.smokeSpans) {
      if (t < s.$1) {
        next = math.min(next, s.$1);
        break;
      }
      if (t <= s.$2) return const FrameAnimating(30);
    }
    return FrameIdle(next.isFinite ? next : null);
  }

  // MARK: - Flight

  /// Ballistic flight with linear drag `k` and gravity `g` (y down), `s` seconds after launch.
  static Offset _fly(Offset p, double vx, double vy, double g, double k, double s) {
    final e = (1 - math.exp(-k * s)) / k;
    final vt = g / k;
    return Offset(p.dx + vx * e, p.dy + (vy - vt) * e + vt * s);
  }

  /// The comet `tau` seconds after launch: decelerating up to the break, as a shell nears its apex.
  static Offset _rocket(FwShell s, double tau) {
    final q = clamp01(tau / climb);
    final up = q * (2 - q);
    final wiggle = math.sin(q * 17 + s.spin) * (1 - q) * 1.4;
    return Offset(s.from.dx + (s.at.dx - s.from.dx) * (0.25 * q + 0.75 * up) + wiggle, s.from.dy + (s.at.dy - s.from.dy) * up);
  }

  static (double, double) _rocketVelocity(FwShell s, double tau) {
    final q = clamp01(tau / climb);
    return ((s.at.dx - s.from.dx) * (0.25 + 0.75 * (2 - 2 * q)) / climb, (s.at.dy - s.from.dy) * (2 - 2 * q) / climb);
  }

  /// Light a shell gives off `sb` seconds after its break: the flash of the burst charge and the
  /// glow of its burning stars.
  static (double, double) _light(FwShell s, double sb) {
    if (sb < 0) return (0, 0);
    final flash = math.exp(-sb / 0.05);
    final L = s.life;
    final fade = sb < L * 0.45 ? 1.0 : math.max(0.0, 1 - (sb - L * 0.45) / (L * 0.75));
    return (flash, s.power * smoothstep(0, 0.04, sb) * fade * fade);
  }

  /// The points on a word's letters, grouped by letter, once [GlyphSampler] has them.
  static List<List<Offset>> _points(FireworksPrepared p, FwWord w) {
    final cached = w.points;
    if (cached != null) return cached;
    final lay = p.layout;
    final pts = GlyphSampler.points(w.text, lay.font, w.width, lay.ascent, lay.descent, 0.1 * lay.fontSize);
    if (pts == null) return const [];
    final out = [for (var i = 0; i < w.letters.length; i++) <Offset>[]];
    if (w.letters.isNotEmpty) {
      for (final pt in pts) {
        out[_letterIndex(w.letters, pt.dx)].add(pt);
      }
    }
    return w.points = out;
  }

  // MARK: - Draw

  @override
  void paint(Canvas canvas, Size size, FireworksPrepared p, double t, MacEnv env) {
    final g = p.geo, u = g.unit, fs = g.fs;
    final rm = env.reduceMotion, low = env.lowPower;
    final colors = p.colors;
    final P = p.P;
    final white = P, gold = P + 1, silver = P + 2, ember = P + 3;
    const whiteC = RGBA(1, 1, 1);
    final hz = g.horizon;

    final sky = p.sky;
    if (sky != null) {
      canvas.drawImageRect(sky, Rect.fromLTWH(0, 0, sky.width.toDouble(), sky.height.toDouble()), Rect.fromLTWH(0, 0, g.W, g.H),
          Paint()..filterQuality = FilterQuality.medium);
    } else {
      canvas.drawRect(Rect.fromLTWH(0, 0, g.W, g.H), Paint()..color = fxFromRgba(p.night));
    }

    final active = <int>[];
    for (var i = 0; i < p.lines.length; i++) {
      final l = p.lines[i];
      if (t >= l.launch - 0.02 && t <= l.gone) active.add(i);
    }

    // Lights: every shell in the air, and (for the smoke) the burning words.
    final lights = <_Light>[];
    final wordLights = <_Light>[];
    for (final li in active) {
      final l = p.lines[li];
      final lift = rm ? 0.0 : _lift(l.pushes, t);
      for (final w in l.words) {
        final s = w.shell;
        if (rm) {
          final appear = smoothstep(w.start - 0.5, w.start - 0.15, t) * (1 - smoothstep(l.exit, l.exit + 0.4, t));
          if (appear > 0.01) {
            lights.add(_Light(Offset(w.origin.dx + w.width / 2, w.origin.dy), colors[w.color], w.color, w.salt, 0, 0.35 * appear,
                w.width * 0.5 + fs * 1.4));
          }
          continue;
        }
        final sb = t - s.burst;
        if (sb >= 0 && sb < s.span) {
          final (flash, glow) = _light(s, sb);
          // The cloud of stars sinks as they slow down.
          final vt = s.gravity / s.drag;
          final sag = vt * sb - vt * (1 - math.exp(-s.drag * sb)) / s.drag;
          final spread = s.reach * (1 - math.exp(-s.drag * sb));
          if (flash > 0.003 || glow > 0.003) {
            lights.add(_Light(Offset(s.at.dx, s.at.dy + sag), colors[s.color], s.color, s.salt, flash, glow, math.max(spread, fs * 0.8)));
          }
        }
        final lastBreak = w.breakAt.isEmpty ? l.exit : w.breakAt.reduce(math.max);
        if (sb > 0.05 && t < lastBreak + burnOut) {
          final on = smoothstep(0.05, 0.25, sb) * (1 - smoothstep(lastBreak - 0.1, lastBreak + burnOut, t));
          final sung = t >= w.start ? 1.0 + 0.5 * (1 - smoothstep(w.end, w.end + 0.9, t)) : 0.75;
          wordLights.add(_Light(Offset(w.origin.dx + w.width / 2, w.origin.dy - lift), colors[w.color], w.color, w.salt, 0, on * sung,
              w.width * 0.5 + fs * 0.6));
        }
      }
    }

    final add = Paint()..blendMode = BlendMode.plus;

    // MARK: Light on the sky
    final skyRect = Rect.fromLTWH(0, 0, g.W, hz + 2);
    if (lights.isNotEmpty) {
      canvas.save();
      canvas.clipRect(skyRect);
      final skyH = hz - g.top;
      var fr = 0.0, fg = 0.0, fb = 0.0;
      for (final gl in lights) {
        fr += gl.color.r * gl.flash;
        fg += gl.color.g * gl.flash;
        fb += gl.color.b * gl.flash;
        // The air around the shell, lit by its stars.
        final R = gl.reach * 2.3 + fs * 1.5;
        final a = 0.085 * gl.glow + 0.45 * gl.flash;
        if (a > 0.004) {
          canvas.drawCircle(
            gl.c,
            R,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(gl.c, R, [
                fxFromRgba(gl.color.mix(whiteC, 0.3 * math.min(1, gl.flash * 2)).alpha(a)),
                fxFromRgba(gl.color.alpha(a * 0.42)),
                fxFromRgba(gl.color.alpha(a * 0.14)),
                fxFromRgba(gl.color.alpha(0)),
              ], const [0, 0.22, 0.5, 1]),
          );
        }
        // The haze over the horizon flares under it.
        final ha = (0.15 * gl.glow + 0.30 * gl.flash) / (1 + math.pow(math.max(0, hz - gl.c.dy) / (skyH * 0.9), 2));
        if (ha > 0.004) {
          _ellipse(canvas, Offset(gl.c.dx, hz), g.W * 0.36 + gl.reach, skyH * 0.34,
              [fxFromRgba(gl.color.alpha(ha)), fxFromRgba(gl.color.alpha(ha * 0.3)), _clear], const [0, 0.5, 1], BlendMode.plus);
        }
      }
      // The flash lights the whole sky for an instant.
      final fl = math.max(fr, math.max(fg, fb));
      if (fl > 0.01) {
        final k = 0.085 * math.min(fl, 1.5) / fl;
        canvas.drawRect(skyRect, Paint()
          ..blendMode = BlendMode.plus
          ..color = fxFromRgba(RGBA(fr * k, fg * k, fb * k)));
      }
      canvas.restore();
    }

    // MARK: Smoke
    if (!rm && p.puffs.isNotEmpty && p.smoke != null) _drawSmoke(canvas, p, t, lights, wordLights);

    if (active.isEmpty) {
      _drawFront(canvas, p);
      return;
    }

    // Batches: sparks behind the words, sparks over them, glints, glow sprites, reflections.
    final back = _Batch(), over = _Batch(), water = _Batch();
    final glints = List<Path?>.filled(levels, null);
    final halos = <_Halo>[];
    final haloCap = low ? 60 : (g.full ? 420 : 320);
    final rockets = <(FwShell, double)>[];

    /// Bucket for colour c at alpha a, or -1 when too faint to draw (or not a number).
    int bucket(int c, double a) {
      if (!(a > 0)) return -1;
      final lv = (math.min(a, 1) * levels).round() - 1;
      return lv < 0 ? -1 : c * levels + lv;
    }

    double flicker(int a, int b, double rate, double on) {
      final (h, _, _) = hash3(a, b, (t * rate).floor(), p.seed ^ 0xC4AC);
      return h < on ? 1 : 0.18;
    }

    void halo(Offset c, double r, int ci, double a) {
      if (a > 0.02 && halos.length < haloCap) halos.add(_Halo(c, r, ci, a));
    }

    void glint(int level, Offset c, double r) => _glint(glints[level] ??= Path(), c, r);

    /// A star with a white-hot core and its colour around it, blurred along its motion.
    void star(Offset p1, Offset p0, double r, int ci, double al, double core) {
      final bi = bucket(ci, al);
      if (bi >= 0) back.streak(bi, p1, p0, r);
      final wi = bucket(white, al * core);
      if (wi >= 0) back.streak(wi, p1, p0, r * 0.5);
    }

    /// The stars of one shell `sb` seconds after its break.
    void shellStars(FwShell s, double sb) {
      final kp = _params(s.kind);
      final k = s.drag, gr = s.gravity;
      final V = s.reach * k;
      final n = s.count;
      final charcoal =
          s.kind == FwKind.willow || s.kind == FwKind.brocade || s.kind == FwKind.palm || (s.kind == FwKind.crossette && s.color >= P);

      /// A hanging trail behind a star: fading segments through where it was, each bit of it
      /// sinking since, with glitter shed along it.
      void trail(Offset Function(double) pos, double age, double len, double al, double r, int ci, double glitter, int key) {
        final segs = low ? 4 : 7;
        final droop = fs * 0.9;
        var prev = pos(age);
        for (var j = 1; j <= segs; j++) {
          final back_ = len * j / segs;
          final te = age - back_;
          if (!(te > 0)) break;
          var q = pos(te);
          q = Offset(q.dx, q.dy + 0.5 * droop * back_ * back_);
          final a = al * 0.55 * (1 - (j - 1) / segs);
          final bi = bucket(ci, a);
          if (bi >= 0) back.streak(bi, prev, q, r * (1 - 0.5 * j / segs));
          prev = q;
        }
        if (!(glitter > 0) || low) return;
        final dt = glitter;
        final m1 = (age / dt).floor(), m0 = math.max(1, ((age - len) / dt).ceil());
        if (m1 < m0) return;
        for (var m = m0; m <= m1; m++) {
          final te = m * dt;
          final e = age - te;
          final q0 = pos(te);
          final (a, b, _) = hash3(key, m, 91, p.seed);
          final q = Offset(q0.dx + (a - 0.5) * fs * 0.25 * e, q0.dy + 0.5 * fs * 1.6 * e * e + (b - 0.5) * fs * 0.06);
          final x = e / len;
          final ga = al * math.pow(math.max(0, 1 - x), 1.3) * flicker(key, m, 28, 0.5);
          final bi = bucket(x < 0.2 ? white : gold, ga);
          if (bi >= 0) back.dot(bi, q, math.max(0.5, (1.05 - 0.4 * x) * u));
        }
      }

      for (var i = 0; i < n; i++) {
        final (a, b, c) = hash3(s.salt, i, 21, p.seed);
        double vx, vy;
        switch (s.kind) {
          case FwKind.ring:
            // A ring of stars seen at an angle: a tilted ellipse.
            final th = i / n * 2 * math.pi + s.spin + (a - 0.5) * 0.04;
            final sp = V * (0.97 + 0.06 * b);
            final ex = math.cos(th) * sp, ey = math.sin(th) * sp * s.ring;
            vx = ex * math.cos(s.roll) - ey * math.sin(s.roll);
            vy = ex * math.sin(s.roll) + ey * math.cos(s.roll);
          case FwKind.palm || FwKind.crossette:
            final th = (i + (a - 0.5) * 0.35) / n * 2 * math.pi + s.spin;
            final sp = V * (0.86 + 0.16 * b);
            vx = math.cos(th) * sp;
            vy = math.sin(th) * sp;
          default:
            // Even directions on a sphere, seen from the side: a filled shell with a dense rim.
            final z = 1 - 2 * (i + 0.5) / n;
            final rr = math.sqrt(1 - z * z);
            final th = i * 2.399963 + s.spin + (a - 0.5) * 0.25;
            final sp = V * rr * (0.9 + 0.14 * b);
            vx = math.cos(th) * sp;
            vy = math.sin(th) * sp;
        }
        final life = s.life * (0.84 + 0.3 * c);
        Offset pos(double e) => _fly(s.at, vx, vy, gr, k, e);

        if (s.kind == FwKind.crossette) {
          // Comets that split into four at the end of their run.
          final split = life;
          if (sb < split) {
            final x = sb / split;
            final al = smoothstep(0, 0.02, sb);
            final p1 = pos(sb), p0 = pos(math.max(0, sb - shutter));
            star(p1, p0, math.max(0.7, 1.9 * u), s.color, al, 0.6);
            trail(pos, sb, kp.trail, al * 0.9, math.max(0.6, 1.4 * u), charcoal ? gold : s.color, low ? 0 : 0.03, s.salt * 31 + i);
            halo(p1, 7 * u, s.color, 0.3 * (1 - x * 0.5));
          } else {
            final e = sb - split;
            final ps = pos(split);
            final ek = math.exp(-k * split), vt = gr / k;
            final pvx = vx * ek, pvy = (vy - vt) * ek + vt;
            final base = math.atan2(vy, vx) + math.pi / 4;
            final cl = 0.85 * (0.85 + 0.3 * b);
            if (e < 0.06) {
              final kk = 1 - e / 0.06;
              final gi = (kk * levels).round() - 1;
              if (gi >= 0) glint(math.min(gi, levels - 1), ps, 5 * u * kk);
            }
            if (!(e < cl)) continue;
            final x = e / cl;
            for (var q = 0; q < 4; q++) {
              final th = base + q * math.pi / 2;
              final sp = s.reach * 0.42 * 2.0;
              final cvx = pvx * 0.3 + math.cos(th) * sp, cvy = pvy * 0.3 + math.sin(th) * sp;
              Offset cp(double e2) => _fly(ps, cvx, cvy, gr, 2.0, e2);
              var al = x < 0.55 ? 1.0 : math.pow(math.max(0, (1 - x) / 0.45), 1.2).toDouble();
              if (x > 0.6) al *= flicker(s.salt + i, q, 26, 0.6);
              final p1 = cp(e), p0 = cp(math.max(0, e - shutter));
              star(p1, p0, math.max(0.6, (1.6 - 0.7 * x) * u), s.color, al, 0.5);
              trail(cp, e, 0.22, al * 0.8, math.max(0.5, 1.1 * u), charcoal ? gold : s.color, 0, 0);
              if (x < 0.5) halo(p1, 5.5 * u, s.color, 0.22 * (1 - x / 0.5));
            }
          }
          continue;
        }
        if (s.kind == FwKind.crackle && sb >= life) {
          // Dragon eggs: the spent star pops into a cluster of white crackles.
          final pe = pos(life);
          final nc = low ? 2 : 5;
          for (var j = 0; j < nc; j++) {
            final (d, e, f) = hash3(s.salt * 7 + i, j, 27, p.seed);
            final at = life + 0.03 + 0.42 * d;
            final age = sb - at;
            if (!(age >= 0 && age < 0.07)) continue;
            final kk = 1 - age / 0.07;
            final q = Offset(pe.dx + (e - 0.5) * fs * 0.9, pe.dy + (f - 0.5) * fs * 0.9 + age * fs);
            final bi = bucket(white, kk);
            if (bi >= 0) back.dot(bi, q, math.max(0.8, 1.5 * u));
            final gi = (kk * levels).round() - 1;
            if (gi >= 0) glint(math.min(gi, levels - 1), q, (1.6 + 2 * e) * u * kk);
            halo(q, 6 * u, white, 0.4 * kk);
          }
          continue;
        }
        if (!(sb < life)) continue;
        final x = sb / life;
        final p1 = pos(sb), p0 = pos(math.max(0, sb - shutter));
        final hot = sb < 0.06 + 0.04 * a;
        switch (s.kind) {
          case FwKind.willow || FwKind.brocade:
            // Charcoal stars: a dim golden head that slows, droops and hangs, under a long trail of
            // glitter.
            final brocade = s.kind == FwKind.brocade;
            var al = smoothstep(0, 0.03, sb) * (x < 0.5 ? 1.0 : math.pow(math.max(0, (1 - x) / 0.5), 1.1).toDouble());
            if (x > 0.55) al *= flicker(s.salt, i, 20, 0.7);
            final ci = hot ? white : (x > 0.7 ? ember : s.color);
            star(p1, p0, math.max(0.6, ((brocade ? 1.7 : 1.45) - 0.6 * x) * u), ci, al * (brocade ? 1 : 0.85), brocade ? 0.45 : 0.25);
            trail(pos, sb, kp.trail, al * (brocade ? 0.95 : 0.8), math.max(0.55, (brocade ? 1.15 : 1.0) * u), x > 0.6 ? ember : s.color,
                low ? 0 : (brocade ? 0.06 : 0.085), s.salt * 31 + i);
            if (x < 0.4) halo(p1, (brocade ? 6.5 : 5) * u, s.color, (brocade ? 0.28 : 0.18) * (1 - x / 0.4));
          case FwKind.palm:
            // Fronds: heavy comets that arc over and fall under thick trails.
            var al = smoothstep(0, 0.02, sb) * (x < 0.6 ? 1.0 : math.pow(math.max(0, (1 - x) / 0.4), 1.2).toDouble());
            if (x > 0.65) al *= flicker(s.salt, i, 18, 0.7);
            final ci = hot ? white : s.color;
            star(p1, p0, math.max(0.8, (2.6 - 0.9 * x) * u), ci, al, 0.55);
            trail(pos, sb, kp.trail, al, math.max(0.8, 2.0 * u), s.color >= P ? gold : s.color, low ? 0 : 0.022, s.salt * 31 + i);
            halo(p1, 10 * u, s.color, 0.4 * (1 - x));
          case FwKind.strobe:
            // Strobing stars: a slow, hanging cloud that blinks white.
            final lit = smoothstep(0, 0.03, sb);
            if (sb < 0.3) {
              star(p1, p0, math.max(0.6, 1.3 * u), hot ? white : silver, lit * (1 - sb / 0.3) * 0.8, 0.3);
            } else {
              final rate = 8 + 7 * b;
              final ph = sb * rate + a;
              final on = ph - ph.floorToDouble() < 0.32;
              if (on) {
                final al = x < 0.8 ? 1.0 : (1 - x) / 0.2;
                final bi = bucket(white, al);
                if (bi >= 0) back.dot(bi, p1, math.max(0.8, 1.7 * u));
                halo(p1, 7 * u, white, 0.35 * al);
              }
            }
          default:
            // Peony, chrysanthemum, ring, crackle: colour stars that burn white-hot, then in colour,
            // then flicker out.
            var al = smoothstep(0, 0.025, sb) * (x < 0.55 ? 1.0 : math.pow(math.max(0, (1 - x) / 0.45), 1.25).toDouble());
            if (x > 0.6) al *= flicker(s.salt, i, 26, 0.62);
            final r = math.max(0.6, (2.1 - 0.9 * x) * u);
            // Some stars go out as dim orange embers.
            final ci = hot ? white : (x > 0.72 && b < 0.4 ? ember : s.color);
            star(p1, p0, r, ci, al, x < 0.5 ? 0.5 * (1 - x / 0.5) : 0);
            if (s.kind == FwKind.chrysanthemum) {
              trail(pos, sb, kp.trail, al, r * 0.7, s.color, low ? 0 : 0.05, s.salt * 31 + i);
            } else {
              // The star's glow persisting behind it.
              final ti = bucket(s.color, al * (hot ? 0.75 : 0.36) * (1 - x));
              if (ti >= 0) back.streak(ti, p0, pos(math.max(0, sb - 0.16)), r * 0.6);
            }
            if (x < 0.7 && (i % 2 == 0 || n < 60)) halo(p1, r * 6.5, hot ? white : s.color, (hot ? 0.6 : 0.42) * (1 - x / 0.7));
        }
      }

      // The pistil: an inner sphere in a second colour.
      for (var i = 0; i < s.pistil; i++) {
        final (a, b, c) = hash3(s.salt, i, 23, p.seed);
        final life = 0.7 + 0.35 * c;
        if (!(sb < life)) continue;
        final th = i / s.pistil * 2 * math.pi + s.spin + a * 0.3;
        final sp = V * 0.4 * (0.85 + 0.25 * b);
        final vx = math.cos(th) * sp, vy = math.sin(th) * sp;
        final p1 = _fly(s.at, vx, vy, gr, k * 1.3, sb);
        final p0 = _fly(s.at, vx, vy, gr, k * 1.3, math.max(0, sb - 0.06));
        final x = sb / life;
        final al = (1 - x * x) * (x > 0.5 ? flicker(s.salt, i + 100, 30, 0.6) : 1);
        star(p1, p0, math.max(0.5, 1.3 * u), s.pistilColor, al, 0.3);
      }
    }

    // MARK: Shells
    if (!rm) {
      for (final li in active) {
        final l = p.lines[li];
        final lift = _lift(l.pushes, t);
        for (var wi = 0; wi < l.words.length; wi++) {
          final w = l.words[wi];
          final s = w.shell;
          final tau = t - s.launch;
          final sb = t - s.burst;
          final o = Offset(w.origin.dx, w.origin.dy - lift);
          final pts = _points(p, w);

          // The comet and the glitter it sheds on the way up.
          if (tau >= 0 && tau < climb) rockets.add((s, tau));
          final trunk = s.kind == FwKind.palm;
          final shedLife = trunk ? 1.0 : 0.62;
          if (tau >= 0 && tau < climb + shedLife) {
            final dt = low ? 0.03 : (trunk ? 0.009 : 0.014);
            final m0 = math.max(0, ((tau - shedLife) / dt).floor()), m1 = (math.min(tau, climb) / dt).floor();
            for (var m = m0; m <= m1; m++) {
              final (a, b, c) = hash3(s.salt, m, 11, p.seed);
              final (d, e, f) = hash3(s.salt, m, 12, p.seed);
              final te = (m + a) * dt;
              final age = tau - te;
              // Most are tiny and short-lived; a few big ones fall a long way.
              final bright = d > 0.78;
              final life = (trunk ? 0.4 + 0.5 * b : 0.16 + 0.3 * b) * (bright ? 1.9 : 1);
              if (!(te <= climb && age > 0 && age < life)) continue;
              final (vx, vy) = _rocketVelocity(s, te);
              final spread = fs * (trunk ? 1.6 : 2.2) * (0.4 + 0.6 * e);
              final ang = c * 2 * math.pi;
              final svx = vx * 0.1 + math.cos(ang) * spread, svy = vy * 0.1 + math.sin(ang) * spread * 0.6;
              final start = _rocket(s, te);
              final pt = _fly(start, svx, svy, fs * 3.2, 3.2, age);
              final p0 = _fly(start, svx, svy, fs * 3.2, 3.2, math.max(0, age - 0.035));
              final x = age / life;
              final al = math.pow(math.max(0, 1 - x), 1.3) * flicker(s.salt, m, 34, 0.6) * (bright ? 1 : 0.75);
              final bi = bucket(x < 0.15 ? white : (x < 0.6 ? gold : ember), al);
              final r = ((trunk ? 1.5 : 1.0) + (bright ? 0.6 : 0) - 0.5 * x) * u * (0.7 + 0.3 * f);
              if (bi >= 0) back.streak(bi, pt, p0, math.max(0.45, r));
              // Its reflection, if it is low enough to show in the water.
              final ry = 2 * hz - pt.dy;
              if (ry > hz + 1 && ry < g.H) {
                final ff = (ry - hz) / math.max(g.H - hz, 1);
                final ri = bucket(gold, al * 0.32 * (1 - ff));
                if (ri >= 0) water.dot(ri, Offset(pt.dx + math.sin(ry * 0.9 + t * 6) * 2 * u, ry), math.max(0.6, 1.1 * u));
              }
            }
          }

          if (sb >= 0 && sb < s.span) shellStars(s, sb);

          // Sparks from the burst land on the letters and set them alight.
          if (sb >= 0 && sb < 0.6 && pts.isNotEmpty) {
            final cx = o.dx + w.width / 2;
            final n = low ? 14 : 30;
            for (var i = 0; i < n; i++) {
              final (a, b, c) = hash3(w.salt, i, 71, p.seed);
              final lk = (a * pts.length).toInt() % pts.length;
              if (pts[lk].isEmpty) continue;
              final m = pts[lk][(b * pts[lk].length).toInt() % pts[lk].length];
              final T = math.max(w.ignite(m.dx) + (c - 0.3) * 0.035, 0.03);
              if (!(sb < T + 0.28)) continue;
              final dx = m.dx - w.width / 2, dy = m.dy;
              Offset at(double s) {
                final f = Ease.outCubic(s / T);
                final bow = math.sin(f * math.pi) * 0.16;
                return Offset(cx + dx * f - dy * bow, o.dy + dy * f + dx * bow * 0.3);
              }

              final p1 = at(sb), p0 = at(math.max(0, sb - 0.03));
              final al = sb < T ? 1.0 : 1 - (sb - T) / 0.28;
              final bi = bucket(sb < T * 0.7 ? white : w.color, al);
              if (bi >= 0) over.streak(bi, p1, p0, math.max(0.55, 1.25 * u));
            }
          }

          // A gerb at the karaoke edge while the word is sung.
          if (t >= w.start - 0.01 && t < w.end + 0.45) {
            const rate = 90.0;
            final now = (t * rate).floor();
            final n = low ? 18 : 40;
            for (var k = 0; k < n; k++) {
              final idx = now - k;
              final te = idx / rate;
              if (!(te >= w.start && te <= w.end)) continue;
              final (a, b, c) = hash3(idx, wi, li * 7 + 3, p.seed);
              final age = t - te;
              final life = 0.18 + 0.3 * b;
              if (!(age >= 0 && age < life)) continue;
              final ex = o.dx + w.width * w.progress(te);
              final ey = o.dy + (c - 0.5) * fs * 0.5;
              final ang = a * 2 * math.pi;
              final sp = fs * (2.6 + 5.5 * c * c);
              final start = Offset(ex, ey);
              final p1 = _fly(start, math.cos(ang) * sp, math.sin(ang) * sp - fs * 0.6, fs * 3, 4.2, age);
              final p0 = _fly(start, math.cos(ang) * sp, math.sin(ang) * sp - fs * 0.6, fs * 3, 4.2, math.max(0, age - 0.028));
              final x = age / life;
              final bi = bucket(x < 0.15 ? white : gold, math.pow(math.max(0, 1 - x), 1.1).toDouble());
              if (bi >= 0) over.streak(bi, p1, p0, math.max(0.5, (1.2 - 0.45 * x) * u));
            }
            // Glitter twinkles over the part already sung.
            if (t < w.end + 0.1) {
              final edge = w.width * w.progress(t);
              for (var j = 0; j < (low ? 3 : 6); j++) {
                const period = 0.13;
                final ph = j / 6;
                final n = (t / period + ph).floorToDouble();
                final f = t / period + ph - n;
                final (a, b, c) = hash3(n.toInt(), j, li * 97 + wi, p.seed);
                final lk = (a * pts.length).toInt() % math.max<int>(pts.length, 1);
                if (!(lk < pts.length) || pts[lk].isEmpty) continue;
                final m = pts[lk][(c * pts[lk].length).toInt() % pts[lk].length];
                if (!(m.dx < edge)) continue;
                final k = math.sin(f * math.pi);
                final gi = (k * levels).round() - 1;
                if (gi >= 0) glint(math.min(gi, levels - 1), Offset(o.dx + m.dx, o.dy + m.dy), (2.5 + 4 * b) * u * k);
              }
            }
          }

          // Lances flare here and there along the burning letters.
          final firstBreak = w.breakAt.isEmpty ? l.exit : w.breakAt.reduce(math.min);
          final burning = sb > igniteSpan + 0.15 && t < firstBreak - 0.05;
          if (burning && pts.isNotEmpty) {
            for (var j = 0; j < (low ? 2 : 4); j++) {
              const period = 0.19;
              final ph = j / 4 + w.phase;
              final n = (t / period + ph).floorToDouble();
              final f = t / period + ph - n;
              final (a, b, c) = hash3(n.toInt(), j, w.salt + 5000, p.seed);
              final lk = (a * pts.length).toInt() % pts.length;
              if (pts[lk].isEmpty) continue;
              final m = pts[lk][(c * pts[lk].length).toInt() % pts[lk].length];
              final k = math.sin(f * math.pi) * (0.5 + 0.5 * b);
              final gi = (k * levels).round() - 1;
              if (gi >= 0) glint(math.min(gi, levels - 1), Offset(o.dx + m.dx, o.dy + m.dy), (1.6 + 2.6 * b) * u * k);
            }
          }

          // Burning lances drip the odd spark.
          if (!low && sb > 0.3 && pts.isNotEmpty) {
            const dt = 0.3;
            final m1 = ((t - s.burst - 0.3) / dt).floor();
            for (var m = math.max(0, m1 - 4); m <= math.max(0, m1); m++) {
              final (a, b, c) = hash3(w.salt, m, 81, p.seed);
              final born = s.burst + 0.3 + (m + a) * dt;
              final age = t - born;
              final life = 0.5 + 0.45 * b;
              if (!(born < firstBreak && age > 0 && age < life)) continue;
              final lk = (c * pts.length).toInt() % pts.length;
              if (pts[lk].isEmpty) continue;
              final m0 = pts[lk][(b * 977).toInt() % pts[lk].length];
              final start = Offset(w.origin.dx + m0.dx, w.origin.dy - _lift(l.pushes, born) + m0.dy);
              final vx = (a - 0.5) * fs * 0.5, vy = -fs * 0.15 * c;
              final p1 = _fly(start, vx, vy, fs * 2.6, 2.0, age);
              final p0 = _fly(start, vx, vy, fs * 2.6, 2.0, math.max(0, age - 0.05));
              final x = age / life;
              final al = math.pow(math.max(0, 1 - x), 1.2) * (x > 0.4 ? flicker(w.salt, m, 24, 0.6) : 1) * 0.9;
              final bi = bucket(x < 0.15 ? white : (x < 0.55 ? gold : ember), al);
              if (bi >= 0) over.streak(bi, p1, p0, math.max(0.5, (1.1 - 0.4 * x) * u));
            }
          }

          // Burning out: each letter flares and drips a few embers that fall away.
          if (t >= firstBreak - 0.1) {
            final nd = low ? 3 : 7;
            for (var k = 0; k < w.breakAt.length; k++) {
              final b = w.breakAt[k];
              if (!(t >= b - 0.1 && t < b + 1.8)) continue;
              for (var j = 0; j < nd; j++) {
                final (a, bb, c) = hash3(w.salt, k * 16 + j, 51, p.seed);
                final (a2, b2, c2) = hash3(w.salt, k * 16 + j, 52, p.seed);
                final born = b - 0.06 + 0.42 * a * a;
                final age = t - born;
                final life = 0.6 + 0.75 * bb;
                if (!(age > 0 && age < life)) continue;
                final lp = k < pts.length ? pts[k] : const <Offset>[];
                final Offset m0;
                if (lp.isEmpty) {
                  final L = w.letters[k];
                  m0 = Offset(L.x0 + (L.x1 - L.x0) * c, (c2 - 0.5) * fs * 0.5);
                } else {
                  m0 = lp[(c * lp.length).toInt() % lp.length];
                }
                final start = Offset(w.origin.dx + m0.dx, w.origin.dy - _lift(l.pushes, born) + m0.dy);
                final vx = (a2 - 0.5) * fs * 1.7, vy = -fs * (0.05 + 0.6 * b2);
                final p1 = _fly(start, vx, vy, fs * 2.3, 2.1, age);
                final p0 = _fly(start, vx, vy, fs * 2.3, 2.1, math.max(0, age - 0.045));
                final pt = _fly(start, vx, vy, fs * 2.3, 2.1, math.max(0, age - 0.2));
                final x = age / life;
                var al = math.pow(math.max(0, 1 - x), 1.15) * smoothstep(0, 0.03, age);
                if (x > 0.3) al *= flicker(w.salt + k, j, 22, 0.64);
                final r = math.max(0.55, (1.4 - 0.6 * x) * u);
                final bi = bucket(x < 0.08 ? white : (x < 0.5 ? gold : ember), al.toDouble());
                if (bi >= 0) over.streak(bi, p1, p0, r);
                final ti = bucket(gold, al * 0.4);
                if (ti >= 0) over.streak(ti, p0, pt, r * 0.6);
                if (a2 < 0.22 && age < 0.09) {
                  final kk = 1 - age / 0.09;
                  final gi = (kk * levels).round() - 1;
                  if (gi >= 0) glint(math.min(gi, levels - 1), p1, (3 + 4 * c2) * u * kk);
                }
              }
            }
          }
        }
      }
    }

    // MARK: Rockets, stars and their glow, behind the city
    final goldC = colors[gold];
    for (final (s, tau) in rockets) {
      const n = 9;
      final pts = [for (var j = 0; j < n; j++) _rocket(s, math.max(0, tau - j * 0.013))];
      final head = pts[0], tail = pts[n - 1];
      final left = <Offset>[], right = <Offset>[];
      for (var j = 0; j < n; j++) {
        final a = pts[math.max(0, j - 1)], b = pts[math.min(n - 1, j + 1)];
        final dx = a.dx - b.dx, dy = a.dy - b.dy;
        final len = math.max(math.sqrt(dx * dx + dy * dy), 0.001);
        final wdt = (1.7 - 1.45 * j / (n - 1)) * u * (s.kind == FwKind.palm ? 1.4 : 1);
        left.add(Offset(pts[j].dx - dy / len * wdt, pts[j].dy + dx / len * wdt));
        right.add(Offset(pts[j].dx + dy / len * wdt, pts[j].dy - dx / len * wdt));
      }
      final trail = Path()..moveTo(left[0].dx, left[0].dy);
      for (final q in left.skip(1)) {
        trail.lineTo(q.dx, q.dy);
      }
      for (final q in right.reversed) {
        trail.lineTo(q.dx, q.dy);
      }
      trail.close();
      final fade = smoothstep(0, 0.06, tau) * (0.82 + 0.18 * flicker(s.salt, 7, 40, 0.5));
      if ((head - tail).distanceSquared > 1e-6) {
        canvas.drawPath(
            trail,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.linear(head, tail, [fxFromRgba(goldC.mix(whiteC, 0.6).alpha(0.95 * fade)), fxFromRgba(goldC.alpha(0))]));
      }
      canvas.drawCircle(head, 2.4 * u, Paint()
        ..blendMode = BlendMode.plus
        ..color = fxFromRgba(whiteC.alpha(0.95 * fade)));
      halos.add(_Halo(head, 13 * u, gold, 0.55 * fade));
    }
    back.flush(canvas, (bi) => fxFromRgba(colors[bi ~/ levels].alpha((bi % levels + 1) / levels)));
    final haloImg = p.halo;
    if (halos.isNotEmpty && haloImg != null) {
      final xf = <RSTransform>[], rects = <Rect>[], cols = <Color>[];
      const S = _haloSize;
      for (final h in halos) {
        xf.add(RSTransform.fromComponents(
            rotation: 0, scale: h.r * 2 / S, anchorX: S / 2, anchorY: S / 2, translateX: h.c.dx, translateY: h.c.dy));
        rects.add(const Rect.fromLTWH(0, 0, S, S));
        cols.add(fxFromRgba(colors[h.color].alpha(math.min(1, h.a))));
      }
      canvas.drawAtlas(haloImg, xf, rects, cols, BlendMode.modulate, null, Paint()
        ..blendMode = BlendMode.plus
        ..filterQuality = FilterQuality.low);
    }

    // MARK: The city and the water
    _drawFront(canvas, p);
    if (lights.isNotEmpty) {
      final skyH = hz - g.top;
      // Walls and roofs catch the light of each burst, falling off with distance.
      final facade = p.facade;
      if (facade != null) {
        final band = Rect.fromLTWH(0, p.frontRect.top, g.W, hz + 2 - p.frontRect.top);
        canvas.save();
        canvas.clipRect(band);
        canvas.saveLayer(band, add);
        for (final gl in lights) {
          final height = math.max(0, hz - gl.c.dy);
          final k = (0.55 * gl.glow + 1.5 * gl.flash) / (1 + math.pow(height / (skyH * 0.75), 2));
          if (!(k > 0.01)) continue;
          final R = g.W * 0.32 + gl.reach * 1.5;
          final c = Offset(gl.c.dx, hz - (hz - g.cityTop) * 0.4);
          canvas.drawCircle(
            c,
            R,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(c, R, [
                fxFromRgba(gl.color.alpha(math.min(1, 0.55 * k))),
                fxFromRgba(gl.color.alpha(math.min(1, 0.26 * k))),
                fxFromRgba(gl.color.alpha(math.min(1, 0.08 * k))),
                fxFromRgba(gl.color.alpha(0)),
              ], const [0, 0.25, 0.6, 1]),
          );
        }
        canvas.drawImageRect(facade, Rect.fromLTWH(0, 0, facade.width.toDouble(), facade.height.toDouble()), p.frontRect,
            Paint()
              ..blendMode = BlendMode.dstIn
              ..filterQuality = FilterQuality.low);
        canvas.restore();
        canvas.restore();
      }
      // The glitter path: a column of broken reflections on the water under each burst.
      final depth = math.max(g.H - hz, 1.0);
      if (!rm) {
        for (final gl in lights) {
          final k = 0.5 * gl.glow + 1.4 * gl.flash;
          if (!(k > 0.02)) continue;
          final n = low ? 22 : 72;
          final wide = 0.5 + gl.reach / (fs * 3);
          for (var j = 0; j < n; j++) {
            final (a, b, c) = hash3(gl.key, j, 41, p.seed);
            final f = math.pow(a, 1.35).toDouble();
            final y = hz + 1.5 * u + f * depth;
            final spread = fs * (0.18 + 1.2 * f) * wide;
            final side = b + c - 1;
            final x = gl.c.dx + side * 2 * spread + math.sin(t * (1.3 + 2 * c) + j) * 2.5 * u * (1 + 2 * f);
            final len = fs * (0.1 + 0.42 * c) * (0.45 + f) * wide;
            final tw = 0.5 + 0.5 * math.sin(t * (5 + 7 * b) + j * 1.7);
            final al = k * 1.15 * math.pow(math.max(0, 1 - f), 0.5) * tw * (1 - side.abs() * 1.1);
            final ci = gl.flash > 0.3 ? white : gl.ci;
            final bi = bucket(ci, al);
            if (bi >= 0) water.bar(bi, x - len / 2, y, len, math.max(0.7, (0.7 + 1.1 * f) * u));
          }
        }
      }
      // The water's sheen under the burst.
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, hz, g.W, depth));
      for (final gl in lights) {
        final a = (0.16 * gl.glow + 0.4 * gl.flash) / (1 + math.pow(math.max(0, hz - gl.c.dy) / (skyH * 0.9), 2));
        if (!(a > 0.004)) continue;
        _ellipse(canvas, Offset(gl.c.dx, hz), gl.reach * 0.9 + fs * 1.5, depth * 1.3,
            [fxFromRgba(gl.color.alpha(a)), fxFromRgba(gl.color.alpha(a * 0.25)), _clear], const [0, 0.5, 1], BlendMode.plus);
      }
      water.flush(canvas, (bi) => fxFromRgba(colors[bi ~/ levels].mix(whiteC, 0.25).alpha((bi % levels + 1) / levels)));
      canvas.restore();
    }

    // MARK: Words
    final fills = <_Fill>[];
    final airs = <(Offset, double, RGBA, double)>[];
    Rect? region;
    for (final li in active) {
      final l = p.lines[li];
      final lift = rm ? 0.0 : _lift(l.pushes, t);
      var any = false;
      for (var wi = 0; wi < l.words.length; wi++) {
        final w = l.words[wi];
        final sb = t - w.shell.burst;
        final S = colors[w.color];
        // Burning in the shell's colour like a lance, white-hot where it's sung, then a bright burn
        // after.
        final body = S.mix(whiteC, 0.42).mix(p.ink, 0.12);
        final hot = S.mix(whiteC, 0.86);
        final sungMix = smoothstep(w.end, w.end + 0.9, t);
        final sung = hot.mix(S.mix(whiteC, 0.58), sungMix);
        final o = Offset(w.origin.dx, w.origin.dy - lift);
        final firstBreak = w.breakAt.isEmpty ? l.exit : w.breakAt.reduce(math.min);
        final lance = 0.9 + 0.1 * valueNoise(t * 9 + w.phase * 3, p.seed + li * 31 + wi);

        if (rm) {
          final appear = smoothstep(w.start - 0.5, w.start - 0.15, t) * (1 - smoothstep(l.exit, l.exit + 0.4, t));
          if (!(appear > 0.004)) continue;
          any = true;
          final base = t < w.end ? body : sung;
          List<(double, RGBA)>? stops;
          if (t >= w.start && t < w.end) stops = _wipe(w.width, w.progress(t), hot, base, appear, fs);
          final glowA = (t >= w.start && t < w.end + 0.3 ? 0.85 : 0.55) * appear;
          fills.add(_Fill(w.text, null, o, stops == null ? base.alpha(appear) : null, stops, w.width, S, glowA));
          airs.add((Offset(o.dx + w.width / 2, o.dy), w.width, S, 0.10 * appear));
          continue;
        }

        if (!(sb >= 0.0)) continue;
        any = true;
        if (t < firstBreak - 0.22) {
          // Ignition from the burst centre outward, then the karaoke wipe: all a function of x, so
          // one gradient per word carries it.
          final igniting = sb < igniteSpan + 0.6;
          final singing = t >= w.start && t < w.end;
          var heatSum = 0.0, onSum = 0.0;
          List<(double, RGBA)>? stops;
          RGBA? solid;
          if (igniting || singing) {
            final edgeX = w.width * w.progress(t);
            final feather = math.max(4.0, fs * 0.16);
            final n = igniting ? 12 : 2;
            final xs = [for (var i = 0; i <= n; i++) w.width * i / n];
            if (singing) {
              for (final e in [edgeX - feather, edgeX, edgeX + feather]) {
                if (e > 0 && e < w.width) xs.add(e);
              }
              xs.sort();
            }
            stops = [];
            for (final x in xs) {
              final ig = w.ignite(x);
              final on = smoothstep(ig - 0.03, ig + 0.05, sb);
              final heat = on * math.exp(-math.max(0, sb - ig) / 0.17);
              heatSum += heat;
              onSum += on;
              var c = (t < w.end ? body : sung).mix(whiteC, 0.9 * heat);
              if (singing) c = c.mix(hot, 1 - smoothstep(edgeX - feather, edgeX + feather, x));
              stops.add((x / math.max(w.width, 1), c.alpha(on)));
            }
            heatSum /= xs.length;
            onSum /= xs.length;
          } else {
            onSum = 1;
            solid = t < w.start ? body : sung;
          }
          var glowA = 0.5 * lance;
          if (t >= w.start) glowA = (0.55 + 0.45 * (1 - sungMix)) * lance;
          glowA = math.min(1, glowA + 0.7 * heatSum) * onSum;
          fills.add(_Fill(w.text, null, o, solid, stops, w.width, S, glowA));
          airs.add((
            Offset(o.dx + w.width / 2, o.dy),
            w.width,
            S,
            (0.08 + 0.1 * heatSum + (t >= w.start ? 0.05 * (1 - sungMix) : 0)) * onSum * lance,
          ));
        } else {
          // Burning out: letter by letter, an orange flare, then down through ember red to dark.
          final emberC = colors[ember];
          const deep = RGBA(0.62, 0.10, 0.03);
          var glowSum = 0.0;
          for (var k = 0; k < w.letters.length; k++) {
            final letter = w.letters[k];
            final b = w.breakAt[k];
            final d = smoothstep(b, b + burnOut, t);
            if (!(d < 0.999)) continue;
            final pre = smoothstep(b - 0.22, b, t);
            final flare = t >= b ? math.exp(-(t - b) / 0.07) : 0.0;
            var a = math.pow(1 - d, 1.8).toDouble();
            if (pre > 0 && t < b) a *= 1 - 0.3 * pre * (1 - flicker(w.salt, k, 30, 0.55)) / 0.82;
            var base = t < w.end ? (letter.mid < w.width * w.progress(t) ? hot : body) : sung;
            if (t < w.start) base = body;
            var c = base.mix(emberC.mix(whiteC, 0.35), 0.55 * pre).mix(whiteC, 0.6 * flare);
            c = c.mix(emberC, smoothstep(0, 0.4, d)).mix(deep, smoothstep(0.3, 0.9, d));
            final ga = (0.5 * lance + 0.8 * flare) * (1 - d);
            glowSum += ga;
            fills.add(_Fill(w.text, letter, o, c.alpha(a), null, w.width, t >= b ? emberC : S, ga));
          }
          airs.add((Offset(o.dx + w.width / 2, o.dy), w.width, emberC, 0.08 * glowSum / math.max(w.letters.length, 1)));
        }
      }
      if (any) {
        final r = l.rect.shift(Offset(0, -lift));
        region = region == null ? r : region.expandToInclude(r);
      }
    }

    // The air around each burning word glows in its colour.
    for (final (c, wdt, col, a) in airs) {
      if (!(a > 0.004)) continue;
      _ellipse(canvas, c, wdt / 2 + fs * 1.1, fs * 1.25, [fxFromRgba(col.alpha(a)), fxFromRgba(col.alpha(a * 0.35)), _clear],
          const [0, 0.5, 1], BlendMode.plus);
    }
    // Glow: the words blurred over the lyric block. They glow like burning lances.
    if (fills.isNotEmpty) {
      final lay = p.layout;
      final reg = region;
      if (reg != null) {
        final clip = reg.intersect(Rect.fromLTWH(0, 0, g.W, hz));
        if (clip.width > 0 && clip.height > 0) {
          canvas.save();
          canvas.clipRect(clip);
          final sigma = fs * (low ? 0.12 : 0.17);
          for (final f in fills) {
            if (!(f.glowAlpha > 0.01)) continue;
            final col = fxFromRgba(f.glow.alpha((math.min(1.0, f.glowAlpha) * 32).roundToDouble() / 32));
            final paint = Paint()
              ..color = col
              ..blendMode = BlendMode.plus
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
            final key = 'fwglow|${col.toARGB32()}|${sigma.toStringAsFixed(2)}';
            final letter = f.letter;
            if (letter == null) {
              MacText.drawWith(canvas, f.text, lay.font, paint, key, f.o, anchor: MacAnchor.leading);
            } else {
              MacText.drawWith(canvas, letter.text, lay.font, paint, key, Offset(f.o.dx + letter.x0, f.o.dy), anchor: MacAnchor.leading);
            }
          }
          canvas.restore();
        }
      }
      for (final f in fills) {
        final letter = f.letter;
        final solid = f.solid;
        if (letter != null) {
          lay.drawLetter(canvas, letter, f.o, fxFromRgba(solid!));
        } else if (solid != null) {
          lay.drawWord(canvas, f.text, f.o, fxFromRgba(solid));
        } else {
          // A gradient across the word: its text masked by the gradient in a small layer.
          final stops = f.stops!;
          final bounds = Rect.fromLTRB(f.o.dx - fs * 0.3, f.o.dy - fs, f.o.dx + f.width + fs * 0.3, f.o.dy + fs);
          canvas.saveLayer(bounds, Paint());
          lay.drawWord(canvas, f.text, f.o, const Color(0xFFFFFFFF));
          canvas.drawRect(
              bounds,
              Paint()
                ..blendMode = BlendMode.srcIn
                ..shader = ui.Gradient.linear(Offset(f.o.dx, 0), Offset(f.o.dx + f.width, 0), [for (final s in stops) fxFromRgba(s.$2)],
                    [for (final s in stops) s.$1.clamp(0.0, 1.0)]));
          canvas.restore();
        }
      }
    }

    // MARK: Sparks over the words
    over.flush(canvas, (bi) => fxFromRgba(colors[bi ~/ levels].mix(whiteC, 0.3).alpha((bi % levels + 1) / levels)));
    for (var lv = 0; lv < levels; lv++) {
      final path = glints[lv];
      if (path == null) continue;
      canvas.drawPath(path, Paint()
        ..blendMode = BlendMode.plus
        ..color = fxFromRgba(whiteC.alpha((lv + 1) / levels)));
    }
  }

  static void _drawFront(Canvas canvas, FireworksPrepared p) {
    final front = p.front;
    if (front == null) return;
    canvas.drawImageRect(front, Rect.fromLTWH(0, 0, front.width.toDouble(), front.height.toDouble()), p.frontRect,
        Paint()..filterQuality = FilterQuality.medium);
  }

  /// A word lit up to `edge` (0...1) with a soft karaoke edge, as gradient stops.
  static List<(double, RGBA)> _wipe(double width, double edge, RGBA lit, RGBA unlit, double alpha, double fs) {
    final w = math.max(width, 1.0);
    final f = math.max(4.0, fs * 0.16) / w;
    final e = edge * (1 + 2 * f) - f;
    return [
      (0, lit.alpha(alpha)),
      (math.max(0.0, math.min(1.0, e - f)), lit.alpha(alpha)),
      (math.max(0.0, math.min(1.0, e + f)), unlit.alpha(alpha)),
      (1, unlit.alpha(alpha)),
    ];
  }

  // MARK: - Smoke

  static void _drawSmoke(Canvas canvas, FireworksPrepared p, double t, List<_Light> lights, List<_Light> wordLights) {
    final g = p.geo;
    final atlas = p.smoke!;
    // Puffs born before t - maxPuffLife are long gone.
    var lo = 0, hi = p.puffs.length;
    final from = t - p.maxPuffLife;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (p.puffs[m].born < from) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    if (lo >= p.puffs.length) return;
    final amb = p.ambient;
    final (wx, wy) = p.wind;
    final xf = <RSTransform>[], rects = <Rect>[], cols = <Color>[];
    for (var i = lo; i < p.puffs.length; i++) {
      final pf = p.puffs[i];
      if (pf.born > t) break;
      final age = t - pf.born;
      if (!(age < pf.life)) continue;
      final damp = (1 - math.exp(-1.4 * age)) / 1.4;
      final x = pf.x + pf.vx * damp + wx * age;
      final y = pf.y + pf.vy * damp + (wy - pf.rise) * age;
      final spread = 1 + pf.grow * math.sqrt(age);
      final size = pf.size * spread;
      var a = pf.density * smoothstep(0, 0.45, age) * math.pow(math.max(0, 1 - age / pf.life), 1.3) / (0.6 + 0.4 * spread);
      if (!(a > 0.006 && x + size > 0 && x - size < g.W && y + size > 0 && y - size < g.horizon + size * 0.3)) continue;
      // Lit by the city from below, by every burst near it and by the words burning under it.
      final low01 = clamp01((y - g.top) / math.max(g.horizon - g.top, 1));
      final ak = 0.12 + 0.5 * low01 * low01;
      var lr = amb.r * ak, lg = amb.g * ak, lb = amb.b * ak;
      for (final gl in lights) {
        final dx = x - gl.c.dx, dy = y - gl.c.dy;
        final R = gl.reach * 1.15 + size * 0.35;
        final f = 1 / (1 + (dx * dx + dy * dy) / (R * R));
        final k = (0.75 * gl.glow + 2.4 * gl.flash) * f * f;
        lr += gl.color.r * k;
        lg += gl.color.g * k;
        lb += gl.color.b * k;
      }
      for (final wl in wordLights) {
        final dx = (x - wl.c.dx) / (wl.reach + size * 0.3), dy = (y - wl.c.dy) / (g.fs * 1.6 + size * 0.3);
        final k = 0.5 * wl.glow / (1 + dx * dx + dy * dy);
        lr += wl.color.r * k;
        lg += wl.color.g * k;
        lb += wl.color.b * k;
      }
      final cr = 1 - math.exp(-lr), cg = 1 - math.exp(-lg), cb = 1 - math.exp(-lb);
      // Unlit smoke barely shows against the night: the light makes it.
      a = math.min(1, a * (0.5 + 1.1 * math.max(cr, math.max(cg, cb))));
      xf.add(RSTransform.fromComponents(
        rotation: pf.rot + pf.turn * age,
        scale: size / _smokeSize,
        anchorX: _smokeSize / 2,
        anchorY: _smokeSize / 2,
        translateX: x,
        translateY: y,
      ));
      rects.add(Rect.fromLTWH(pf.sprite % 4 * (_smokeSize + 4) + 2, 2, _smokeSize, _smokeSize));
      cols.add(Color.from(alpha: fxClamp(a), red: fxClamp(cr), green: fxClamp(cg), blue: fxClamp(cb)));
    }
    if (xf.isEmpty) return;
    canvas.drawAtlas(atlas, xf, rects, cols, BlendMode.modulate, null, Paint()..filterQuality = FilterQuality.low);
  }

  static double fxClamp(num v) => v < 0 ? 0 : (v > 1 ? 1 : v.toDouble());

  // MARK: - Sprites

  static const double _haloSize = 48;
  static const double _smokeSize = 128;

  /// A soft glow (a bright core in a wide falloff), white: drawAtlas tints it per star.
  static ui.Image? _haloSprite() {
    const S = _haloSize;
    return _bitmap(const Rect.fromLTWH(0, 0, S, S), 1, (cg) {
      const c = RGBA(1, 1, 1);
      _ellipseCG(cg, const Offset(S / 2, S / 2), S / 2, S / 2, [c.alpha(1), c.alpha(0.42), c.alpha(0.16), c.alpha(0.05), c.alpha(0)],
          const [0, 0.1, 0.28, 0.58, 1]);
    }).$1;
  }

  /// Four puffs of smoke side by side: overlapping soft billows with wisps at the rim and thin
  /// spots inside.
  static ui.Image? _smokeAtlas() {
    const S = _smokeSize, cell = S + 4;
    return _bitmap(const Rect.fromLTWH(0, 0, cell * 4, cell), 1, (cg) {
      for (var v = 0; v < 4; v++) {
        cg.save();
        cg.translate(v * cell + 2, 2);
        cg.clipRect(const Rect.fromLTWH(0, 0, S, S));
        cg.saveLayer(const Rect.fromLTWH(0, 0, S, S), Paint());
        final rng = SeededRandom(0x5E0CE000, v + 1);
        const white = RGBA(1, 1, 1);
        for (var i = 0; i < 46; i++) {
          final ang = rng.unit() * 2 * math.pi;
          final rim = i >= 30;
          final rad = (rim ? rng.range(0.24, 0.4) : math.pow(rng.unit(), 0.8) * 0.26) * S;
          final x = S / 2 + math.cos(ang) * rad, y = S / 2 + math.sin(ang) * rad * 0.82;
          final r = S * (rim ? rng.range(0.05, 0.1) : rng.range(0.1, 0.2)) * (1 - rad / (0.75 * S));
          final a = rim ? rng.range(0.07, 0.14) : rng.range(0.1, 0.2);
          _ellipseCG(cg, Offset(x, y), r, r, [white.alpha(a), white.alpha(a * 0.55), white.alpha(0)], const [0, 0.5, 1]);
        }
        for (var i = 0; i < 9; i++) {
          final ang = rng.unit() * 2 * math.pi, rad = rng.range(0.05, 0.3) * S;
          final r = S * rng.range(0.05, 0.11);
          final a = rng.range(0.12, 0.3);
          _ellipseCG(cg, Offset(S / 2 + math.cos(ang) * rad, S / 2 + math.sin(ang) * rad), r, r, [white.alpha(a), white.alpha(0)],
              const [0, 1], BlendMode.dstOut);
        }
        cg.restore();
        cg.restore();
      }
    }).$1;
  }

  // MARK: - Backdrop

  /// Rasterizes `draw` over `rect` (points, y down) at `s` pixels per point.
  static (ui.Image?, Rect) _bitmap(Rect rect, double s, void Function(Canvas cg) draw) {
    if (!(rect.width > 0.5 && rect.height > 0.5)) return (null, rect);
    final pw = math.max(1, (rect.width * s).ceil()), ph = math.max(1, (rect.height * s).ceil());
    final rec = ui.PictureRecorder();
    final cg = Canvas(rec, Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()));
    cg.scale(s);
    cg.translate(-rect.left, -rect.top);
    draw(cg);
    final pic = rec.endRecording();
    try {
      return (pic.toImageSync(pw, ph), Rect.fromLTWH(rect.left, rect.top, pw / s, ph / s));
    } catch (_) {
      return (null, rect);
    } finally {
      pic.dispose();
    }
  }

  /// `ellipse(_:center:rx:ry:)`: a radial gradient filling an ellipse.
  static void _ellipseCG(Canvas cg, Offset center, double rx, double ry, List<RGBA> colors, List<double> stops,
      [BlendMode mode = BlendMode.srcOver]) {
    if (!(rx > 0 && ry > 0)) return;
    _ellipse(cg, center, rx, ry, [for (final c in colors) fxFromRgba(c)], stops, mode);
  }

  static void _ellipse(Canvas cg, Offset center, double rx, double ry, List<Color> colors, List<double> stops, BlendMode mode) {
    if (!(rx > 0 && ry > 0)) return;
    cg.save();
    cg.translate(center.dx, center.dy);
    cg.scale(rx, ry);
    cg.drawCircle(Offset.zero, 1, Paint()
      ..blendMode = mode
      ..shader = ui.Gradient.radial(Offset.zero, 1, colors, stops));
    cg.restore();
  }

  /// `drawLinearGradient` from y0 to y1 across the canvas; [before] / [after] extend it past its
  /// ends (CoreGraphics draws nothing outside them otherwise).
  static void _vGradient(Canvas cg, double W, List<RGBA> colors, List<double> stops, double y0, double y1,
      {bool before = false, bool after = false, BlendMode mode = BlendMode.srcOver}) {
    final top = before ? -1e5 : y0, bottom = after ? 1e5 : y1;
    if (!(bottom > top)) return;
    cg.drawRect(
        Rect.fromLTRB(-10, top, W + 10, bottom),
        Paint()
          ..blendMode = mode
          ..shader = ui.Gradient.linear(Offset(0, y0), Offset(0, y1), [for (final c in colors) fxFromRgba(c)], stops));
  }

  static void _paintSky(Canvas cg, FwGeo g, _SkyTint tint) {
    final skyH = g.horizon - g.top;
    final cityMax = g.horizon - g.cityTop;
    _vGradient(cg, g.W, [tint.zenith, tint.mid, tint.low, tint.horizon], const [0, 0.45, 0.8, 1], g.top - skyH * 0.1, g.horizon,
        before: true, after: true);
    // The dome of city light, brightest over the dense parts of the skyline.
    _ellipseCG(cg, Offset(g.W * 0.5, g.horizon), g.W * 0.9, skyH * 0.6,
        [tint.cityGlow.alpha(0.5), tint.cityGlow.alpha(0.2), tint.cityGlow.alpha(0.06), tint.cityGlow.alpha(0)], const [0, 0.3, 0.62, 1]);
    for (final cx in const [0.27, 0.71]) {
      _ellipseCG(cg, Offset(g.W * cx, g.horizon), g.W * 0.24, skyH * 0.32,
          [tint.cityGlow.alpha(0.22), tint.cityGlow.alpha(0.07), tint.cityGlow.alpha(0)], const [0, 0.45, 1]);
    }
    final rng = SeededRandom(0x5CA77E25);
    // Stars, thinning toward the glow of the city (most of them faint).
    final su = math.max(0.35, math.min(g.W / 1512, g.H / 720));
    final count = math.min(math.max(g.W * skyH / 3000, 70), 520).toInt();
    final dot = Paint();
    for (var i = 0; i < count; i++) {
      final y = g.top + (skyH - cityMax * 0.6) * math.pow(rng.unit(), 1.2);
      final x = rng.unit() * g.W;
      final m = rng.unit();
      final mag = m * m * m;
      final fade = 1 - smoothstep(g.top + skyH * 0.4, g.horizon - cityMax * 0.8, y);
      final a = (0.14 + 0.8 * mag) * (0.15 + 0.85 * fade);
      final r = math.max(0.4, (0.32 + 0.95 * mag) * su);
      final hue = rng.unit();
      final col = hue < 0.22 ? const RGBA(0.76, 0.84, 1.0) : (hue > 0.86 ? const RGBA(1.0, 0.86, 0.72) : const RGBA(0.96, 0.96, 1.0));
      if (mag > 0.55) _ellipseCG(cg, Offset(x, y), r * 5, r * 5, [col.alpha(a * 0.3), col.alpha(0)], const [0, 1]);
      cg.drawOval(Rect.fromLTWH(x - r, y - r, r * 2, r * 2), dot..color = fxFromRgba(col.alpha(a)));
    }
    // Thin banks of cloud low over the city, lit from below by its light.
    for (var i = 0; i < 7; i++) {
      final cx = rng.range(-0.05, 1.05) * g.W, cy = g.horizon - cityMax * rng.range(1.0, 3.2);
      final len = g.W * rng.range(0.12, 0.3), thick = cityMax * rng.range(0.10, 0.22);
      final a = rng.range(0.10, 0.2);
      for (var j = 0; j < 6; j++) {
        final f = j / 5 - 0.5;
        final ex = cx + f * len * 1.4 + rng.range(-0.1, 0.1) * len;
        final ey = cy + rng.range(-0.4, 0.4) * thick;
        final rx = len * rng.range(0.22, 0.4), ry = thick * rng.range(0.6, 1.1);
        _ellipseCG(cg, Offset(ex, ey), rx, ry,
            [tint.cityGlow.mix(const RGBA(0.75, 0.7, 0.75), 0.15).alpha(a), tint.cityGlow.alpha(a * 0.4), tint.cityGlow.alpha(0)],
            const [0, 0.5, 1]);
      }
    }
    // Haze: the air thickens toward the horizon.
    _vGradient(cg, g.W, [tint.haze.alpha(0), tint.haze.alpha(0.22), tint.haze.alpha(0.5)], const [0, 0.6, 1],
        g.horizon - cityMax * 2.6, g.horizon);
  }

  /// The far shore, the skyline and the harbour. With [facade], only the walls and roofs that
  /// catch the bursts' light, as a mask (brighter high up, dimmer in the haze).
  static void _paintCity(Canvas cg, FwGeo g, _SkyTint tint, bool facade) {
    final W = g.W, H = g.H, hz = g.horizon;
    final cityMax = hz - g.cityTop;
    final su = math.max(0.3, math.min(W / 1512, H / 720));
    final rng = SeededRandom(0xC17E5CA9);
    final paint = Paint();
    void fill(RGBA c, double mask) => paint.color = fxFromRgba(facade ? RGBA(1, 1, 1, mask) : c);
    void rect(double x, double y, double w, double h) => cg.drawRect(Rect.fromLTWH(x, y, w, h), paint);

    // Far hills.
    final a1 = rng.range(0, 6.28), a2 = rng.range(0, 6.28), a3 = rng.range(0, 6.28);
    final hill = Path()..moveTo(-2, hz + 2);
    var x = -2.0;
    while (x <= W + 6) {
      final n = x / W;
      final h = cityMax * (0.40 + 0.16 * math.sin(n * 6.1 + a1) + 0.09 * math.sin(n * 14.3 + a2) + 0.04 * math.sin(n * 33 + a3));
      hill.lineTo(x, hz - h);
      x += 4 * su;
    }
    hill
      ..lineTo(W + 6, hz + 2)
      ..close();
    cg.save();
    cg.clipPath(hill);
    if (facade) {
      cg.drawRect(Rect.fromLTWH(0, hz - cityMax, W, cityMax + 2), Paint()..color = fxFromRgba(const RGBA(1, 1, 1, 0.22)));
    } else {
      _vGradient(cg, W, [tint.hill.mix(tint.haze, 0.3), tint.hill.mix(tint.haze, 0.12)], const [0, 1], hz - cityMax * 0.6, hz);
    }
    cg.restore();

    double profile(double n) {
      final a = math.exp(-math.pow((n - 0.27) / 0.13, 2)), b = 0.9 * math.exp(-math.pow((n - 0.71) / 0.11, 2));
      return 0.42 + 0.58 * math.max(a, b);
    }

    final lit = <(double, double, double, double, RGBA)>[];
    const warm = RGBA(1.0, 0.80, 0.52), cool = RGBA(0.74, 0.86, 1.0);

    // Distant blocks, pale in the haze.
    x = -rng.range(0, 20) * su;
    while (x < W) {
      final w = rng.range(7, 19) * su;
      final h = cityMax * rng.range(0.24, 0.5) * (0.75 + 0.45 * profile(x / W));
      fill(tint.far, 0.42);
      rect(x, hz - h, w, h + 2);
      var wy = hz - h + 3 * su;
      while (wy < hz - 3 * su) {
        var wx = x + 1.5 * su;
        while (wx < x + w - 2 * su) {
          if (rng.unit() < 0.07) {
            final c = (rng.unit() < 0.7 ? warm : cool).alpha(rng.range(0.14, 0.32));
            if (!facade) {
              cg.drawRect(Rect.fromLTWH(wx, wy, 1.3 * su, 1.6 * su), Paint()..color = fxFromRgba(c));
            }
          }
          wx += 3 * su;
        }
        wy += 3.8 * su;
      }
      x += w + (rng.unit() < 0.25 ? rng.range(1, 5) * su : 0);
    }
    // A veil of haze in front of them.
    if (!facade) _vGradient(cg, W, [tint.haze.alpha(0), tint.haze.alpha(0.28)], const [0, 1], hz - cityMax * 0.7, hz);

    // Near skyline.
    final beacons = <Offset>[];
    final blocks = <(double, double, double)>[];
    x = -rng.range(0, 30) * su;
    while (x < W) {
      final w = rng.range(16, 50) * su;
      final prof = profile((x + w / 2) / W);
      final h = cityMax * (0.2 + 0.72 * prof * rng.range(0.45, 1.0));
      final topY = hz - h;
      final shade = rng.range(-0.004, 0.006);
      final body = RGBA(tint.near.r + shade, tint.near.g + shade, tint.near.b + shade * 1.4);
      fill(body, 0.78 + shade * 30);
      rect(x, topY, w, h + 2);
      blocks.add((x, w, h));
      // Roof.
      final kind = rng.unit();
      var peak = topY;
      var mast = x + w * rng.range(0.3, 0.7);
      if (kind < 0.40) {
        if (rng.unit() < 0.5) {
          final bw = w * rng.range(0.25, 0.45), bh = rng.range(2.5, 6) * su;
          final bx = x + rng.range(0.1, 0.9) * (w - bw);
          rect(bx, topY - bh, bw, bh + 1);
          peak = topY - bh;
          mast = bx + bw * rng.range(0.3, 0.7);
        }
      } else if (kind < 0.60) {
        final h2 = h * rng.range(0.1, 0.2), w2 = w * rng.range(0.55, 0.75);
        rect(x + (w - w2) / 2, topY - h2, w2, h2 + 1);
        final h3 = h2 * 0.8, w3 = w2 * 0.55;
        rect(x + (w - w3) / 2, topY - h2 - h3, w3, h3 + 1);
        peak = topY - h2 - h3;
        mast = x + w / 2;
      } else if (kind < 0.70) {
        final sw = w * 0.36, sh = w * rng.range(0.7, 1.2);
        cg.drawPath(
            Path()
              ..moveTo(x + w / 2 - sw / 2, topY + 0.5)
              ..lineTo(x + w / 2, topY - sh)
              ..lineTo(x + w / 2 + sw / 2, topY + 0.5)
              ..close(),
            paint);
        peak = topY - sh;
        mast = x + w / 2;
      } else if (kind < 0.80) {
        final rise = w * rng.range(0.2, 0.4);
        final left = rng.unit() < 0.5;
        cg.drawPath(
            Path()
              ..moveTo(x, topY + 0.5)
              ..lineTo(x, left ? topY - rise : topY)
              ..lineTo(x + w, left ? topY : topY - rise)
              ..lineTo(x + w, topY + 0.5)
              ..close(),
            paint);
        peak = topY - rise * (left ? 1 : 0);
        mast = left ? x + 0.6 * su : x + w - 0.6 * su;
      } else if (kind < 0.86) {
        final dw = w * 0.7;
        cg.drawOval(Rect.fromLTWH(x + (w - dw) / 2, topY - dw * 0.42, dw, dw * 0.84), paint);
        peak = topY - dw * 0.42;
        mast = x + w / 2;
      }
      if (rng.unit() < 0.35 || kind >= 0.86) {
        final ax = mast, ah = rng.range(6, 16) * su;
        rect(ax - 0.45 * su, peak - ah, 0.9 * su, ah + 1);
        if (h > cityMax * 0.6) beacons.add(Offset(ax, peak - ah));
      }
      // Faint rim of city light along the roof line.
      if (!facade) cg.drawRect(Rect.fromLTWH(x, topY, w, 0.8 * su), Paint()..color = fxFromRgba(tint.rim.alpha(0.12)));
      // Windows.
      final pitchX = 4.2 * su, pitchY = 5.4 * su;
      final cols = ((w - 4 * su) / pitchX).toInt(), rows = ((h - 6 * su) / pitchY).toInt();
      if (cols > 0 && rows > 0) {
        final margin = (w - cols * pitchX) / 2;
        final offChance = rng.unit();
        for (var r = 0; r < rows; r++) {
          final floorP = rng.unit() < 0.22 ? 0.45 : (offChance < 0.3 ? 0.03 : 0.1);
          for (var c = 0; c < cols; c++) {
            if (!(rng.unit() < floorP)) continue;
            final col = rng.unit() < 0.72 ? warm : cool;
            final a = rng.range(0.35, 0.85);
            final rr = Rect.fromLTWH(x + margin + c * pitchX + 1.1 * su, topY + 4 * su + r * pitchY, 2.0 * su, 2.7 * su);
            if (!facade) cg.drawRect(rr, Paint()..color = fxFromRgba(col.alpha(a)));
            lit.add((rr.center.dx, rr.center.dy, rr.width, rr.height, col.alpha(a)));
          }
        }
      }
      x += w + (rng.unit() < 0.3 ? rng.range(1, 8) * su : 0);
    }
    if (facade) {
      // Walls catch more of the light high up, where nothing shades them.
      _vGradient(cg, W, [const RGBA(1, 1, 1, 1), const RGBA(1, 1, 1, 0.5)], const [0, 1], hz - cityMax * 1.3, hz,
          before: true, mode: BlendMode.dstIn);
      return;
    }
    // Red aircraft lights on the tallest towers.
    for (final b in beacons) {
      _ellipseCG(cg, b, 4 * su, 4 * su, [const RGBA(1, 0.2, 0.15, 0.4), const RGBA(1, 0.2, 0.15, 0)], const [0, 1]);
      cg.drawOval(Rect.fromLTWH(b.dx - 1.1 * su, b.dy - 1.1 * su, 2.2 * su, 2.2 * su), Paint()..color = fxFromRgba(const RGBA(1, 0.3, 0.25, 0.9)));
    }

    // Water: it mirrors the glow over the city near the shore and darkens toward us.
    cg.save();
    cg.clipRect(Rect.fromLTWH(0, hz, W, H - hz));
    _vGradient(cg, W, [tint.waterTop, tint.water, tint.waterDeep], const [0, 0.35, 1], hz, H);
    cg.restore();
    final depth = math.max(H - hz, 1.0);
    final px = Paint();
    // The skyline mirrored dark in the water, broken up by the ripples.
    for (final (bx, bw, bh) in blocks) {
      var ry = hz;
      while (ry < math.min(H, hz + bh * 0.85)) {
        final f = (ry - hz) / math.max(bh * 0.85, 1);
        final jx = rng.range(-1.5, 1.5) * su * (1 + 3 * f);
        cg.drawRect(Rect.fromLTWH(bx + jx, ry, bw, 1.7 * su),
            px..color = fxFromRgba(tint.near.mix(const RGBA(0, 0, 0), 0.3).alpha(0.62 * (1 - f * f))));
        ry += 1.7 * su;
      }
    }
    // Reflected windows: broken vertical columns of shimmer.
    for (final (lx, ly, lw, _, lc) in lit) {
      final ry = hz + (hz - ly) * 0.9;
      if (!(ry < H - 1)) continue;
      final k = 1 - (ry - hz) / depth;
      final n = 2 + (rng.unit() * 4).toInt();
      for (var j = 0; j < n; j++) {
        final jy = ry + j * rng.range(1.6, 3.0) * su;
        final jx = lx + rng.range(-1.2, 1.2) * su * (1 + j * 0.5);
        final fade = 1 - j / (n + 1);
        cg.drawRect(Rect.fromLTWH(jx - lw * 0.75, jy, lw * 1.5, 0.9 * su), px..color = fxFromRgba(lc.alpha(lc.a * 0.42 * k * fade)));
      }
    }
    // Ripples catching the sky.
    for (var i = 0; i < (220 * su + 40).toInt(); i++) {
      final ry = hz + depth * math.pow(rng.unit(), 1.8);
      final len = rng.range(3, 26) * su * (0.6 + 1.4 * (ry - hz) / depth);
      final rx = rng.unit() * W;
      cg.drawRect(Rect.fromLTWH(rx - len / 2, ry, len, 0.7 * su),
          px..color = fxFromRgba(tint.cityGlow.mix(const RGBA(1, 1, 1), 0.1).alpha(rng.range(0.04, 0.11) * (1 - 0.7 * (ry - hz) / depth))));
    }
    // Waterfront: a dark promenade with a string of lamps and their long reflections.
    cg.drawRect(Rect.fromLTWH(0, hz - 1.2 * su, W, 3.2 * su), Paint()..color = fxFromRgba(tint.near.mix(const RGBA(0, 0, 0), 0.3)));
    var lx = rng.range(2, 10) * su;
    while (lx < W) {
      const lamp = RGBA(1.0, 0.82, 0.55);
      _ellipseCG(cg, Offset(lx, hz - 0.6 * su), 3.4 * su, 3.4 * su, [lamp.alpha(0.22), lamp.alpha(0)], const [0, 1]);
      cg.drawOval(Rect.fromLTWH(lx - 0.75 * su, hz - 1.35 * su, 1.5 * su, 1.5 * su), px..color = fxFromRgba(lamp.alpha(0.85)));
      var ry = hz + 3 * su;
      final reach = depth * rng.range(0.12, 0.42);
      while (ry < hz + reach) {
        final k = 1 - (ry - hz) / reach;
        if (rng.unit() < 0.75) {
          final w = rng.range(1.0, 4.0) * su * (1 + (ry - hz) / depth);
          cg.drawRect(Rect.fromLTWH(lx - w / 2 + rng.range(-1.5, 1.5) * su, ry, w, 0.9 * su), px..color = fxFromRgba(lamp.alpha(0.18 * k * k)));
        }
        ry += rng.range(1.6, 4.2) * su;
      }
      lx += rng.range(12, 34) * su;
    }
    // Spectator boats riding at anchor, a lamp or two on each.
    for (var i = 0; i < 4; i++) {
      final f = rng.range(0.25, 0.7);
      final by = hz + depth * f;
      final bs = su * (0.7 + 1.6 * f) * (g.full ? 1.2 : 1);
      final bx = rng.range(0.06, 0.94) * W;
      final bw = rng.range(22, 40) * bs;
      final hullPaint = Paint()..color = fxFromRgba(tint.near.mix(const RGBA(0, 0, 0), 0.4));
      cg.drawPath(
          Path()
            ..moveTo(bx - bw / 2, by - 2.2 * bs)
            ..lineTo(bx + bw / 2, by - 2.2 * bs)
            ..lineTo(bx + bw * 0.42, by)
            ..lineTo(bx - bw * 0.46, by)
            ..close(),
          hullPaint);
      final cabin = rng.unit() < 0.6;
      if (cabin) {
        cg.drawRect(Rect.fromLTWH(bx - bw * 0.18, by - 5.0 * bs, bw * 0.34, 2.9 * bs), hullPaint);
      } else {
        cg.drawRect(Rect.fromLTWH(bx - 0.35 * bs, by - 15 * bs, 0.7 * bs, 13 * bs), hullPaint);
      }
      final lamp = rng.unit() < 0.6 ? const RGBA(1.0, 0.8, 0.5) : const RGBA(0.85, 0.92, 1.0);
      final lp = Offset(bx + rng.range(-0.3, 0.3) * bw, by - (cabin ? 4.0 : 9.0) * bs);
      _ellipseCG(cg, lp, 3.5 * bs, 3.5 * bs, [lamp.alpha(0.3), lamp.alpha(0)], const [0, 1]);
      cg.drawOval(Rect.fromLTWH(lp.dx - 0.7 * bs, lp.dy - 0.7 * bs, 1.4 * bs, 1.4 * bs), px..color = fxFromRgba(lamp.alpha(0.9)));
      var ry = by + 1.5 * bs;
      while (ry < math.min(H, by + depth * 0.3)) {
        final k = 1 - (ry - by) / (depth * 0.3);
        if (rng.unit() < 0.7) {
          final w = rng.range(1.5, 4.5) * bs;
          cg.drawRect(Rect.fromLTWH(lp.dx - w / 2 + rng.range(-1.2, 1.2) * bs, ry, w, 0.8 * bs), px..color = fxFromRgba(lamp.alpha(0.22 * k)));
        }
        ry += rng.range(1.5, 3.5) * bs;
      }
    }
  }

  /// A four-pointed glint.
  static void _glint(Path path, Offset c, double r) {
    final q = r * 0.16;
    path
      ..moveTo(c.dx + r, c.dy)
      ..lineTo(c.dx + q, c.dy + q)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - q, c.dy + q)
      ..lineTo(c.dx - r, c.dy)
      ..lineTo(c.dx - q, c.dy - q)
      ..lineTo(c.dx, c.dy - r)
      ..lineTo(c.dx + q, c.dy - q)
      ..close();
  }
}

const _clear = Color(0x00000000);

// MARK: - Model

enum FwKind { peony, chrysanthemum, willow, brocade, palm, ring, crossette, crackle, strobe }

/// How a kind of shell flies: radius and star count relative to a peony, burn time (s), drag (per
/// s), gravity (font sizes per s²), brightness of its light, and how long its stars' trails hang
/// (s; 0 for none).
class _KindParams {
  const _KindParams(this.reach, this.count, this.life, this.drag, this.gravity, this.power, this.trail);
  final double reach, count, life, drag, gravity, power, trail;
}

_KindParams _params(FwKind k) => switch (k) {
      FwKind.peony => const _KindParams(1.00, 92, 2.05, 2.10, 2.4, 1.00, 0),
      FwKind.chrysanthemum => const _KindParams(1.04, 76, 2.20, 2.05, 2.3, 1.00, 0.46),
      FwKind.willow => const _KindParams(1.16, 58, 3.40, 3.00, 1.9, 0.80, 1.15),
      FwKind.brocade => const _KindParams(1.10, 50, 2.60, 2.60, 2.1, 0.95, 0.78),
      FwKind.palm => const _KindParams(1.20, 9, 2.30, 1.60, 2.7, 0.85, 0.62),
      FwKind.ring => const _KindParams(1.06, 50, 1.95, 2.15, 2.2, 0.85, 0),
      FwKind.crossette => const _KindParams(0.78, 12, 0.55, 1.70, 2.4, 0.90, 0.30),
      FwKind.crackle => const _KindParams(0.90, 50, 1.15, 2.40, 2.6, 0.95, 0),
      FwKind.strobe => const _KindParams(0.92, 52, 2.60, 2.40, 1.5, 0.60, 0),
    };

class FwShell {
  const FwShell({
    required this.kind,
    required this.launch,
    required this.burst,
    required this.from,
    required this.at,
    required this.reach,
    required this.count,
    required this.pistil,
    required this.color,
    required this.pistilColor,
    required this.salt,
    required this.spin,
    required this.ring,
    required this.roll,
    required this.life,
    required this.drag,
    required this.gravity,
    required this.power,
    required this.span,
  });
  final FwKind kind;
  final double launch, burst;
  final Offset from, at;

  /// How far the main stars fly before drag stops them.
  final double reach;
  final int count, pistil;
  final int color, pistilColor;
  final int salt;
  final double spin;

  /// Ring shells: the ring's squash and roll.
  final double ring, roll;
  final double life, drag, gravity, power;

  /// Anything of it is drawn until burst + span.
  final double span;
}

class FwWord {
  FwWord(this.text, this.start, this.end, this.origin, this.width, this.letters, this.breakAt, this.color, this.shell, this.phase, this.salt);
  final String text;
  final double start, end;

  /// Left edge / vertical centre on the canvas, before any lift; the word spans `width`.
  final Offset origin;
  final double width;
  final List<FxLetter> letters;

  /// Per letter: when it burns out (song time).
  final List<double> breakAt;
  final int color;
  final FwShell shell;
  final double phase;
  final int salt;

  /// Points on the letters (relative to the origin), grouped by letter, once sampled.
  List<List<Offset>>? points;

  double progress(double t) => clamp01((t - start) / math.max(end - start, 0.1));

  /// Seconds after the burst at which local x catches fire (from the burst centre outward).
  double ignite(double x) {
    final half = math.max(width / 2, 1.0);
    return 0.02 + FireworksStyle.igniteSpan * math.pow(math.min((x - width / 2).abs() / half, 1), 0.85);
  }
}

/// A puff of smoke: from a break, a climbing comet or a burning word.
class FwPuff {
  const FwPuff({
    required this.born,
    required this.life,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.rise,
    required this.size,
    required this.grow,
    required this.density,
    required this.sprite,
    required this.rot,
    required this.turn,
  });
  final double born, life;
  final double x, y, vx, vy;

  /// Upward drift (points per second) on top of the wind: warm smoke off the lances rises.
  final double rise;
  final double size, grow, density;
  final int sprite;
  final double rot, turn;
}

class FwPush {
  const FwPush(this.at, this.by);
  final double at, by;
}

class FwLine {
  const FwLine(this.words, this.launch, this.exit, this.gone, this.pushes, this.rect);
  final List<FwWord> words;
  final double launch, exit, gone;
  final List<FwPush> pushes;

  /// The lyric block on the canvas before any lift, padded for glow.
  final Rect rect;
}

class FwGeo {
  const FwGeo(this.W, this.H, this.top, this.horizon, this.cityTop, this.cy, this.unit, this.fs, this.full);
  final double W, H, top, horizon, cityTop, cy, unit, fs;
  final bool full;
}

/// A light in the sky: a burst (flash and glow) or a burning word.
class _Light {
  const _Light(this.c, this.color, this.ci, this.key, this.flash, this.glow, this.reach);
  final Offset c;
  final RGBA color;
  final int ci, key;
  final double flash, glow, reach;
}

class _Halo {
  const _Halo(this.c, this.r, this.color, this.a);
  final Offset c;
  final double r;
  final int color;
  final double a;
}

/// A word (or one of its letters) to fill: a solid colour or gradient stops across the word.
class _Fill {
  const _Fill(this.text, this.letter, this.o, this.solid, this.stops, this.width, this.glow, this.glowAlpha);
  final String text;
  final FxLetter? letter;
  final Offset o;
  final RGBA? solid;
  final List<(double, RGBA)>? stops;
  final double width;
  final RGBA glow;
  final double glowAlpha;
}

class FireworksPrepared {
  FireworksPrepared._({
    required this.layout,
    required this.lines,
    required this.colors,
    required this.P,
    required this.ink,
    required this.sky,
    required this.front,
    required this.frontRect,
    required this.facade,
    required this.halo,
    required this.smoke,
    required this.puffs,
    required this.maxPuffLife,
    required this.smokeSpans,
    required this.ambient,
    required this.wind,
    required this.night,
    required this.geo,
    required this.seed,
  });

  final EffectLayout layout;
  final List<FwLine> lines;

  /// Palette colours, then white-hot, gold, silver and ember.
  final List<RGBA> colors;
  // ignore: non_constant_identifier_names
  final int P;
  final RGBA ink;
  final ui.Image? sky, front;
  final Rect frontRect;

  /// The city's walls and roofs as a mask, for the light of the bursts.
  final ui.Image? facade;

  /// A soft white glow sprite, and four smoke sprites side by side.
  final ui.Image? halo, smoke;

  /// Every puff of smoke in the song, by birth.
  final List<FwPuff> puffs;
  final double maxPuffLife;

  /// When some smoke is still drifting (merged, sorted).
  final List<(double, double)> smokeSpans;
  final RGBA ambient;
  final (double, double) wind;
  final RGBA night;
  final FwGeo geo;
  final int seed;
}

/// Sparks batched by bucket (colour and alpha level) and width: round-capped segments for streaks
/// (a thin tail and a round head), round points for dots, butt-capped bars for glints on water.
class _Batch {
  final Map<int, List<double>> _lines = {};
  final Map<int, List<double>> _dots = {};
  final Map<int, List<double>> _bars = {};

  static int _key(int bi, double width) => bi * 64 + (width * 2).round().clamp(1, 63);

  /// A spark moving from p0 to p1: a tapered streak, or a dot when still.
  void streak(int bi, Offset p1, Offset p0, double r) {
    final dx = p1.dx - p0.dx, dy = p1.dy - p0.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < r * 0.9) {
      dot(bi, p1, r);
      return;
    }
    // A thinner tail (round-capped, so it tapers off visually) ending inside the head.
    final w = 0.8 * r;
    final back = (0.5 * r + w / 2) / len;
    (_lines[_key(bi, w)] ??= []).addAll([p0.dx, p0.dy, p1.dx - dx * back, p1.dy - dy * back]);
    dot(bi, p1, r * 0.95);
  }

  void dot(int bi, Offset c, double r) => (_dots[_key(bi, r * 2)] ??= []).addAll([c.dx, c.dy]);

  void bar(int bi, double x, double y, double w, double h) => (_bars[_key(bi, h)] ??= []).addAll([x, y + h / 2, x + w, y + h / 2]);

  void flush(Canvas canvas, Color Function(int bi) color) {
    final paint = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke;
    void draw(Map<int, List<double>> m, ui.PointMode mode, StrokeCap cap) {
      for (final e in m.entries) {
        paint
          ..color = color(e.key ~/ 64)
          ..strokeWidth = (e.key % 64) / 2
          ..strokeCap = cap;
        canvas.drawRawPoints(mode, Float32List.fromList(e.value), paint);
      }
    }

    draw(_lines, ui.PointMode.lines, StrokeCap.round);
    draw(_dots, ui.PointMode.points, StrokeCap.round);
    draw(_bars, ui.PointMode.lines, StrokeCap.butt);
  }
}

// MARK: - Colour

/// The show's colours. Real pyrotechnic hues (strontium red, calcium orange, sodium yellow, barium
/// green, aqua, copper blue, violet, magenta), fired mostly in the album's own hues and nudged a
/// little toward its tone; gold or silver for the charcoal and metal effects.
class _Theme {
  static const hues = [
    RGBA(1.00, 0.24, 0.20), RGBA(1.00, 0.52, 0.16), RGBA(1.00, 0.84, 0.32), RGBA(0.38, 1.00, 0.38),
    RGBA(0.26, 0.92, 0.92), RGBA(0.32, 0.52, 1.00), RGBA(0.70, 0.42, 1.00), RGBA(1.00, 0.36, 0.76),
  ];
  static const base = [1.0, 0.75, 0.6, 0.95, 0.65, 0.95, 0.9, 0.8];

  factory _Theme(MacEnv env) {
    final h = env.colors.highlight;
    final hl = RGBA(h.r, h.g, h.b);
    final (hh, hs, _) = _hsv(hl);
    final w = [...base];
    final pal = [...hues];
    double silverChance;
    final album = env.album;
    if (album != null) {
      final light = RGBA(album.light.r, album.light.g, album.light.b);
      final surf = RGBA(album.surface.r, album.surface.g, album.surface.b);
      final (lhue, ls, _) = _hsv(light);
      final (shue, ss, _) = _hsv(surf);
      for (var i = 0; i < pal.length; i++) {
        final (hue, _, _) = _hsv(hues[i]);
        final a = ls > 0.12 ? _affinity(hue, lhue, 0.085) : 0.0;
        final b = hs > 0.14 ? _affinity(hue, hh, 0.085) : 0.0;
        final c = ss > 0.15 ? _affinity(hue, shue, 0.1) : 0.0;
        w[i] = base[i] * (0.07 + 1.8 * a + 1.0 * b + 0.5 * c);
        pal[i] = hues[i].mix(light.saturated(0.6, value: 1), 0.16 * math.max(a, b));
      }
      silverChance = ls > 0.12 ? 0.2 + 0.6 * (1 - _affinity(lhue, 0.09, 0.16)) : 0.45;
    } else {
      for (var i = 0; i < pal.length; i++) {
        final (hue, _, _) = _hsv(hues[i]);
        w[i] = base[i] * (0.55 + 0.9 * (hs > 0.14 ? _affinity(hue, hh, 0.1) : 0));
      }
      silverChance = 0.3;
    }
    final total = w.reduce((a, b) => a + b);
    return _Theme._(pal, [for (final x in w) x / total], silverChance, const RGBA(1.0, 0.70, 0.32).mix(hl, 0.1), const RGBA(0.86, 0.90, 1.0));
  }

  _Theme._(this.palette, this.weights, this.silverChance, this.gold, this.silver);

  final List<RGBA> palette;
  final List<double> weights;
  final double silverChance;
  final RGBA gold, silver;

  int pick(double r) {
    var acc = 0.0;
    for (var i = 0; i < weights.length; i++) {
      acc += weights[i];
      if (r < acc) return i;
    }
    return weights.length - 1;
  }
}

(double, double, double) _hsv(RGBA c) {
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
  return (h, mx > 0 ? d / mx : 0, mx);
}

/// 1 for the same hue, falling off with the distance around the colour wheel.
double _affinity(double a, double b, double width) {
  var d = (a - b).abs() % 1;
  if (d > 0.5) d = 1 - d;
  return math.exp(-(d / width) * (d / width));
}

class _SkyTint {
  factory _SkyTint(MacEnv env) {
    final album = env.album;
    final shadow = album == null ? null : RGBA(album.shadow.r, album.shadow.g, album.shadow.b);
    final surface = album == null ? null : RGBA(album.surface.r, album.surface.g, album.surface.b);
    RGBA tint(RGBA c, double a) => shadow == null ? c : c.mix(shadow.mix(const RGBA(0, 0, 0), 0.5), a);
    final zenith = tint(const RGBA(0.006, 0.010, 0.034), 0.35);
    final mid = tint(const RGBA(0.016, 0.024, 0.070), 0.35);
    final low = tint(const RGBA(0.050, 0.048, 0.110), 0.3);
    // Light pollution: the warm glow of a city at night.
    const warm = RGBA(0.25, 0.135, 0.13);
    final horizon = surface == null ? warm : warm.mix(surface.saturated(0.4, value: 0.32), 0.36);
    final cityGlow = horizon.mix(const RGBA(0.62, 0.38, 0.28), 0.3);
    final haze = horizon.mix(const RGBA(0.5, 0.45, 0.5), 0.25);
    final hill = low.mix(horizon, 0.35).mix(const RGBA(0, 0, 0), 0.5);
    final far = horizon.mix(low, 0.45).mix(const RGBA(0, 0, 0), 0.62);
    final near = const RGBA(0.016, 0.015, 0.026).mix(horizon, 0.04);
    final rim = horizon.mix(const RGBA(1, 0.8, 0.7), 0.3);
    final waterTop = horizon.mix(const RGBA(0, 0, 0), 0.2);
    final water = mid.mix(const RGBA(0, 0, 0), 0.3);
    final waterDeep = zenith.mix(const RGBA(0, 0, 0), 0.35);
    return _SkyTint._(zenith, mid, low, horizon, cityGlow, haze, hill, far, near, rim, waterTop, water, waterDeep);
  }

  const _SkyTint._(this.zenith, this.mid, this.low, this.horizon, this.cityGlow, this.haze, this.hill, this.far, this.near, this.rim,
      this.waterTop, this.water, this.waterDeep);

  final RGBA zenith, mid, low, horizon, cityGlow, haze;
  final RGBA hill, far, near, rim;
  final RGBA waterTop, water, waterDeep;
}
