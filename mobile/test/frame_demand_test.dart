import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/style_catalog.dart';
import 'package:lyricscreen_mobile/ui/lyric_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/aurora_style.dart';
import 'package:lyricscreen_mobile/ui/styles/branches_style.dart';
import 'package:lyricscreen_mobile/ui/styles/cables_style.dart';
import 'package:lyricscreen_mobile/ui/styles/cereal_style.dart';
import 'package:lyricscreen_mobile/ui/styles/codestyle_style.dart';
import 'package:lyricscreen_mobile/ui/styles/constellation_style.dart';
import 'package:lyricscreen_mobile/ui/styles/construction_style.dart';
import 'package:lyricscreen_mobile/ui/styles/darts_style.dart';
import 'package:lyricscreen_mobile/ui/styles/dj_booth_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/fireworks_style.dart';
import 'package:lyricscreen_mobile/ui/styles/fisheye_style.dart';
import 'package:lyricscreen_mobile/ui/styles/flame_style.dart';
import 'package:lyricscreen_mobile/ui/styles/fx_kit.dart';
import 'package:lyricscreen_mobile/ui/styles/halo_style.dart';
import 'package:lyricscreen_mobile/ui/styles/hyperspace_style.dart';
import 'package:lyricscreen_mobile/ui/styles/ink_style.dart';
import 'package:lyricscreen_mobile/ui/styles/liquid_glass_style.dart';
import 'package:lyricscreen_mobile/ui/styles/mac_kit.dart';
import 'package:lyricscreen_mobile/ui/styles/map_style.dart';
import 'package:lyricscreen_mobile/ui/styles/matrix_style.dart';
import 'package:lyricscreen_mobile/ui/styles/messages_style.dart';
import 'package:lyricscreen_mobile/ui/styles/money_style.dart';
import 'package:lyricscreen_mobile/ui/styles/mosaic_style.dart';
import 'package:lyricscreen_mobile/ui/styles/neon_style.dart';
import 'package:lyricscreen_mobile/ui/styles/notifications_style.dart';
import 'package:lyricscreen_mobile/ui/styles/orbit_style.dart';
import 'package:lyricscreen_mobile/ui/styles/prism_style.dart';
import 'package:lyricscreen_mobile/ui/styles/rain_style.dart';
import 'package:lyricscreen_mobile/ui/styles/scope_style.dart';
import 'package:lyricscreen_mobile/ui/styles/ship_style.dart';
import 'package:lyricscreen_mobile/ui/styles/slime_style.dart';
import 'package:lyricscreen_mobile/ui/styles/spatial_style.dart';
import 'package:lyricscreen_mobile/ui/styles/stained_glass_style.dart';
import 'package:lyricscreen_mobile/ui/styles/stardust_style.dart';
import 'package:lyricscreen_mobile/ui/styles/typeset_style.dart';
import 'package:lyricscreen_mobile/ui/styles/vinyl_style.dart';
import 'package:lyricscreen_mobile/ui/styles/visual_style.dart';
import 'package:lyricscreen_mobile/ui/styles/web_style.dart';
import 'package:material_ui/material_ui.dart';

/// The Mac's frame driver sleeps while a style says nothing moves (`FrameDemand.idle`), so the
/// idle ranges a port gives `macDemandDue` must be the Mac's: a skipped frame has to look like the
/// one on screen. Each style walks the demo song in display-frame steps. Inside every idle stretch
/// each skipped frame is rendered and compared with the frame before it, so any motion the stage
/// would freeze is found with its time.
///
/// Some motion is frozen on the Mac as well, because the Mac style's own demand sleeps through it
/// (for example Reduce Motion skipping colour fades). A port that matches the Mac keeps that, so
/// each style lists such motion as a [_Quirk] with the Mac's reason; anything else fails.
///
/// With Reduce Motion an animating style also skips frames to hold its own rate (30, 24, 10 fps
/// on the Mac). Those frames change by design, so only idle stretches are compared.

const _size = Size(360, 240);
const _step = 1 / 60;
const _from = -1.0; // song time never runs earlier (the Mac's windows start at -1 too)
// Past the song's end far enough that DJ Booth and Vinyl (with Reduce Motion) go to sleep too.
const _to = StyleSample.length + 6;

/// Motion seen at song time t, in an idle stretch whose frame on screen is [shown], that the
/// Mac's demand also sleeps through: the reason, or null.
typedef _Quirk = String? Function(double shown, double t);

/// One style in one environment: its picture and its demand at song time t.
class _Probe {
  _Probe(this.paint, this.demand, [this.quirk]);
  final void Function(Canvas canvas, Size size, double t) paint;
  final FrameDemand Function(double t) demand;
  final _Quirk? quirk;
}

typedef _ProbeFor = _Probe Function(MacEnv env);

_Probe _mac<P>(MacStyle<P> style, MacEnv env, [String? Function(P p, double shown, double t)? quirk]) {
  final p = style.prepare(MacTimeline.of(StyleSample.lyrics, StyleSample.length), env);
  return _Probe(
    (c, size, t) => style.paint(c, size, p, t, env),
    (t) => style.demand(p, t, env),
    quirk == null ? null : (shown, t) => quirk(p, shown, t),
  );
}

typedef _Frames = ({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand});

/// A stage that is not a MacStyle, through its debug hook.
_Probe _stage(_Frames Function(EffectStageArgs args) frames, MacEnv env,
    [String? Function(_Frames f, double shown, double t)? quirk]) {
  final settings = AppSettings.memory()..setReduceMotion(env.reduceMotion);
  final f = frames(EffectStageArgs(
    lyrics: StyleSample.lyrics,
    lineIndex: 0,
    time: 0,
    colors: env.colors,
    albumBackground: env.album,
    canvas: env.canvas,
    settings: settings,
    preview: env.lowPower,
    fullScreen: env.fullScreen,
    duration: StyleSample.length,
  ));
  return _Probe(f.paint, f.demand, quirk == null ? null : (shown, t) => quirk(f, shown, t));
}

MacEnv _env({required bool reduceMotion, bool lowPower = false, bool fullScreen = false}) => MacEnv(
      canvas: _size,
      font: AppSettings.memory().font,
      sizeScale: 1,
      colors: AlbumColors.fallback().vibrant.lyrics,
      album: null,
      fullScreen: fullScreen,
      reduceMotion: reduceMotion,
      lowPower: lowPower,
      seed: macStableHash('style-preview'),
    );

/// The demo song's words, for quirks tied to word timing.
final _words = [for (final l in MacTimeline.of(StyleSample.lyrics, StyleSample.length).lines) ...l.words];

/// Motion seen at frame t happened in (t - step, t]: does that overlap a span?
bool _inAny(Iterable<(double, double)> spans, double t) => spans.any((s) => t > s.$1 && t - _step < s.$2);

ui.Picture _record(_Probe probe, double t) {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Offset.zero & _size);
  canvas.clipRect(Offset.zero & _size);
  probe.paint(canvas, _size, t);
  return rec.endRecording();
}

Future<Uint8List> _pixels(WidgetTester tester, _Probe probe, double t) async {
  final picture = _record(probe, t);
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(_size.width.toInt(), _size.height.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  picture.dispose();
  return bytes!;
}

/// FRAME_DEMAND_DUMP=dir writes both pictures of the first unexplained motion as PNGs.
Future<void> _dump(WidgetTester tester, String name, _Probe probe, double a, double b) async {
  final dir = Platform.environment['FRAME_DEMAND_DUMP'];
  if (dir == null) return;
  for (final t in [a, b]) {
    final picture = _record(probe, t);
    await tester.runAsync(() async {
      final image = await picture.toImage(_size.width.toInt(), _size.height.toInt());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/${name.replaceAll(' ', '_')}_${t.toStringAsFixed(4)}.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }
}

/// Paints the whole song once and lets asynchronous caches (glyph samples, plates) settle, so a
/// later frame never differs only because a cache filled in between.
Future<void> _warm(WidgetTester tester, _Probe probe) async {
  for (var pass = 0; pass < 3; pass++) {
    for (var t = _from; t <= _to; t += 0.1) {
      _record(probe, t).dispose();
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
  }
}

/// Motion inside an idle stretch that the Mac's demand does not sleep through.
class _Miss {
  _Miss(this.shown, this.until, this.at);
  final double shown;
  final double? until;
  final double at; // the first frame of the stretch that moved
  @override
  String toString() => 'idle at ${shown.toStringAsFixed(3)} until ${until?.toStringAsFixed(3)}, moves at ${at.toStringAsFixed(3)}';
}

class _Walk {
  int compared = 0;
  final misses = <_Miss>[];
  final quirks = <String, int>{};
}

Future<_Walk> _walk(WidgetTester tester, String name, _Probe probe, bool reduceMotion) async {
  final steps = ((_to - _from) / _step).round();
  final out = _Walk();
  var last = _from;
  Uint8List? previous;
  for (var i = 1; i <= steps; i++) {
    // Every time is computed the same way, so the frame before t is exactly the time shown.
    final before = _from + (i - 1) * _step, t = _from + i * _step;
    if (macDemandDue(probe.demand, reduceMotion, last, t)) {
      last = t;
      previous = null;
      continue;
    }
    final d = probe.demand(last);
    if (d is! FrameIdle) {
      previous = null; // Reduce Motion holding the style's own rate
      continue;
    }
    if (out.misses.isNotEmpty && out.misses.last.shown == last) continue; // one report per stretch
    previous ??= await _pixels(tester, probe, before);
    final now = await _pixels(tester, probe, t);
    out.compared++;
    if (!listEquals(previous, now)) {
      final reason = probe.quirk?.call(last, t);
      if (reason != null) {
        out.quirks[reason] = (out.quirks[reason] ?? 0) + 1;
      } else {
        if (out.misses.isEmpty) await _dump(tester, name, probe, before, t);
        out.misses.add(_Miss(last, d.until, t));
      }
    }
    previous = now;
  }
  return out;
}

void main() {
  final styles = <String, _ProbeFor>{
    'Ship': (env) => _mac(const ShipStyle(), env),
    'Fisheye': (env) => _mac(const FisheyeStyle(), env),
    'Fisheye Visual': (env) => _mac(const FisheyeStyle(showIcons: true), env),
    'Visual': (env) => _mac(const VisualStyle(), env),
    'Codestyle': (env) => _mac(const CodestyleStyle(), env, (p, shown, t) => _codestyleQuirk(p, shown, t, env)),
    'Codestyle Visual': (env) => _mac(const CodestyleStyle(symbols: true), env, (p, shown, t) => _codestyleQuirk(p, shown, t, env)),
    'Branches': (env) => _mac(const BranchesStyle(), env),
    'Web': (env) => _mac(const WebStyle(), env, (p, shown, t) => _webQuirk(p, t, env)),
    'Typeset': (env) => _mac(const TypesetStyle(), env),
    'Typeset Inverted': (env) => _mac(const TypesetStyle(inverted: true), env),
    'Messages': (env) => _mac(const MessagesStyle(), env, (p, shown, t) => _messagesQuirk(t)),
    'Notifications': (env) => _mac(const NotificationsStyle(), env),
    'Money': (env) => _mac(const MoneyStyle(), env),
    'Map': (env) => _mac(const MapStyle(), env, (p, shown, t) => _mapQuirk(p, t, env)),
    'Hyperspace': (env) => _mac(const HyperspaceStyle(), env, (p, shown, t) => _hyperspaceQuirk(p, t)),
    'Flame': (env) => _mac(const FlameStyle(), env),
    'Fireworks': (env) => _mac(const FireworksStyle(), env),
    // DJBoothStyle: the beams, lasers, confetti and the beat's bob move with t (less under Reduce
    // Motion), while the demand sleeps before the first line's lead-in and after the last's tail.
    'DJ Booth': (env) => _mac(const DJBoothStyle(), env,
        (p, shown, t) => _outsideSong((at) => const DJBoothStyle().demand(p, at, env), shown) ? 'the club moves with no line up' : null),
    'Aurora': (env) => _mac(const AuroraStyle(), env, (p, shown, t) => _auroraQuirk(p, t, env)),
    'Ink': (env) => _mac(const InkStyle(), env, (p, shown, t) => _inkQuirk(p, t)),
    'Neon': (env) => _mac(const NeonStyle(), env),
    'Vinyl': (env) => _mac(const VinylStyle(), env),
    'Stardust': (env) => _mac(const StardustStyle(), env),
    'Prism': (env) => _mac(const PrismStyle(), env),
    'Rain': (env) => _mac(const RainStyle(), env, (p, shown, t) => _glowQuirk(p, t, env, 8)),
    'Orbit': (env) => _mac(const OrbitStyle(), env, (p, shown, t) => _outsideSpansQuirk(p, t)),
    'Scope': (env) => _mac(const ScopeStyle(), env),
    'Liquid Glass': (env) => _mac(const LiquidGlassStyle(), env),
    'Halo': (env) => _mac(const HaloStyle(), env, (p, shown, t) => _glowQuirk(p, t, env, 4)),
    'Spatial': (env) => _mac(const SpatialStyle(), env),
    // ConstellationStyle: the sky twinkles at every t, but with motion on its spans run from 0 to
    // the end of the closing rest (`duration + 2`).
    'Constellation': (env) => _stage(debugConstellationFrames, env,
        (f, shown, t) => _outsideSong(f.demand, shown) ? 'the sky twinkles before and after the song' : null),
    'Darts': (env) => _stage(debugDartsFrames, env),
    'Slime': (env) => _stage(debugSlimeFrames, env),
    'Stained Glass': (env) => _stage(debugStainedGlassFrames, env, (f, shown, t) => _stainedGlassQuirk(f, env, shown, t)),
    // CerealStyle: the milk's sheen and the loops around the rim drift with t, while the demand
    // sleeps until half a second before the first line and from half a second after the last.
    'Cereal': (env) => _stage(debugCerealFrames, env,
        (f, shown, t) => _outsideSong(f.demand, shown) ? 'the milk and the loops drift with no line up' : null),
    'Departures': (env) => _stage(debugMatrixFrames, env),
    'Mosaic': (env) => _stage(debugMosaicFrames, env),
    // CablesStyle: every cable's idle vibration and sag sway with t (a quarter as much under
    // Reduce Motion), while the demand sleeps before the first line and after the last.
    'Cables': (env) => _stage(debugCablesFrames, env,
        (f, shown, t) => _outsideSong(f.demand, shown) ? 'the cables sway with no line up' : null),
    'Construction': (env) => _stage(debugConstructionFrames, env, (f, shown, t) => _constructionQuirk(f, env, shown)),
  };

  for (final MapEntry(key: name, value: probeFor) in styles.entries) {
    for (final rm in [false, true]) {
      testWidgets('$name${rm ? ' with Reduce Motion' : ''}: frames skipped while idle look like the frame shown', (tester) async {
        final probe = probeFor(_env(reduceMotion: rm));
        await _warm(tester, probe);
        final walk = await _walk(tester, name, probe, rm);
        debugPrint('$name rm=$rm: ${walk.compared} idle frames compared; Mac quirks: ${walk.quirks}');
        expect(walk.misses, isEmpty, reason: '$name${rm ? ' (Reduce Motion)' : ''} froze a moving picture:\n${walk.misses.join('\n')}');
      });
    }
  }

  // The gate only saves a frame if nothing else repaints the stage's layer. LyricStage relays out
  // every tick (its LayoutBuilder rebuilds), which repaints whatever shares its layer, so each
  // gated stage needs a layer of its own. Drive the real LyricStage through an idle stretch (no
  // new stage picture) and through an animating one (a new picture every tick).
  for (final MapEntry(key: name, value: probeFor) in styles.entries) {
    testWidgets('$name in LyricStage: idle ticks record no new picture, animating ticks do', (tester) async {
      final id = StyleID.values.firstWhere((s) => s.title == name);
      final moving = _stretch(probeFor(_env(reduceMotion: false)).demand, idle: false);
      expect(moving, isNotNull, reason: '$name never animates');
      var rm = false;
      var idle = _stretch(probeFor(_env(reduceMotion: false)).demand, idle: true);
      if (idle == null) {
        rm = true;
        idle = _stretch(probeFor(_env(reduceMotion: true)).demand, idle: true);
      }
      expect(idle, isNotNull, reason: '$name never sleeps');
      expect(await _newPictures(tester, id, moving!, reduceMotion: false), 5, reason: '$name animating at $moving');
      expect(await _newPictures(tester, id, idle!, reduceMotion: rm), 0,
          reason: '$name idle at $idle${rm ? ' (Reduce Motion)' : ''} still paints: its CustomPaint shares a layer');
    });
  }
}

/// The start of the first 0.1 s stretch where [demand] sleeps throughout (or animates).
double? _stretch(FrameDemand Function(double t) demand, {required bool idle}) {
  for (var t = _from; t < _to; t += _step) {
    var ok = true;
    for (var u = t; u <= t + 0.1; u += 0.01) {
      final d = demand(u);
      if (idle ? !(d is FrameIdle && (d.until == null || d.until! > t + 0.12)) : d is! FrameAnimating) {
        ok = false;
        break;
      }
    }
    if (ok) return t;
  }
  return null;
}

/// Pumps [style] in a LyricStage at `from`, then five 10 ms ticks: how many of them recorded a new
/// picture for the stage's painters (the backdrop has its own layer and is left out).
Future<int> _newPictures(WidgetTester tester, StyleID style, double from, {required bool reduceMotion}) async {
  final settings = AppSettings.memory()..setReduceMotion(reduceMotion);
  Widget at(double t) => MaterialApp(
        home: Center(
          child: SizedBox(
            width: _size.width,
            height: _size.height,
            child: LyricStage(
              style: style,
              lyrics: StyleSample.lyrics,
              time: t,
              colors: AlbumColors.fallback().vibrant.lyrics,
              albumBackground: null,
              settings: settings,
              duration: StyleSample.length,
              backdrop: false,
            ),
          ),
        ),
      );
  await tester.pumpWidget(at(from));
  await tester.pump();
  var last = _stagePictures(tester);
  var fresh = 0;
  for (var k = 1; k <= 5; k++) {
    await tester.pumpWidget(at(from + k * 0.01));
    final now = _stagePictures(tester);
    if (now != last) fresh++;
    last = now;
  }
  await tester.pumpWidget(const SizedBox());
  return fresh;
}

/// The picture layers under the repaint boundary of every CustomPaint on screen.
String _stagePictures(WidgetTester tester) {
  final ids = <int>[];
  void pictures(Layer? l) {
    for (; l != null; l = l.nextSibling) {
      if (l is PictureLayer) ids.add(identityHashCode(l));
      if (l is ContainerLayer) pictures(l.firstChild);
    }
  }

  for (final r in tester.allRenderObjects) {
    if (r is! RenderCustomPaint || r.painter == null) continue;
    RenderObject? b = r;
    while (b != null && !b.isRepaintBoundary) {
      b = b.parent;
    }
    final layer = b?.debugLayer;
    if (layer is ContainerLayer) pictures(layer.firstChild);
  }
  return ids.join(',');
}

// MARK: - Motion the Mac's demand sleeps through as well

/// MessagesStyle grows a bubble around a new word from `start - wordLead - 0.12` (its textW/textH
/// steps), but the word's 120 fps window opens at `start - wordLead`.
String? _messagesQuirk(double t) {
  const lead = MessagesStyle.wordLead;
  return _inAny([for (final w in _words) (w.start - lead - 0.12, w.start - lead)], t)
      ? 'a bubble starts growing 0.12 s before its word window'
      : null;
}

/// WebStyle: the silk ribbons and motes drift whenever motion is on, but the demand only covers
/// them while a web is up. With Reduce Motion (no 30 fps sway window) a web starts growing in at
/// `enter`, before its first strand event, and the silk tails at the word knots keep swaying
/// (`sin(t * 1.3 + k)` is not gated on motion).
String? _webQuirk(WebPrepared p, double t, MacEnv env) {
  if (!env.reduceMotion) return 'the silk and motes drift with no web up';
  if (_inAny([for (final w in p.webs) (w.enter, w.enter + 0.5)], t)) return 'a web grows in before its first strand';
  if (_inAny([for (final w in p.webs) (w.enter, w.exit + WebStyle.exitTime)], t)) return 'the knot tails sway under Reduce Motion';
  return null;
}

/// MapStyle: the river's dashes drift (`dashPhase: -t`) whenever motion is on, though no window
/// covers them; the camera's first move starts 2.2 s before the first word but its window opens
/// 0.95 s before; the last stop's callout fades and its pin settles into a marker at the line's
/// end, after its windows close.
String? _mapQuirk(MapPrepared p, double t, MacEnv env) {
  if (!env.reduceMotion) return 'the river drifts while idle';
  final first = _words.first.start;
  if (_inAny([(first - 2.2, first - 0.95)], t)) return 'the first camera move starts before its window';
  final last = p.stops.isEmpty ? null : p.stops.last;
  if (last != null && _inAny([(last.next - 0.4, last.next)], t)) return 'the last stop settles after its windows';
  return null;
}

/// CodestyleEngine.demand under Reduce Motion: it drops the calm spans (colour fades, ghost dots)
/// although the view still fades them; the highlight's hand-over fade at a word's cut only gets a
/// window when motion is on, though `lit` fades it either way; so does a symbol chip, which
/// still fades in over 0.08 s (Codestyle Visual); and the scroll and caret move in
/// 1 ms glides that get no window (`cD > 0.001`), so a frame drawn inside one sleeps with the move
/// unfinished. Once the song is over the caret switches to its dim state at `blinkStop` (a hard
/// step under Reduce Motion), but only the demand with motion on wakes for it.
String? _codestyleQuirk(CodePrepared p, double shown, double t, MacEnv env) {
  if (!env.reduceMotion) return null;
  if (_inAny([for (var i = 0; i < p.calmStart.length; i++) (p.calmStart[i], p.calmEnd[i])], t)) {
    return 'Reduce Motion sleeps through colour fades and ghost dots';
  }
  final cuts = [
    for (final line in p.lines)
      for (var k = 0; k < line.words.length; k++)
        if (line.wordCut[k].isFinite && CodestyleStyle.litBase(line.words[k], line.wordCut[k]) > 0.02)
          (line.wordCut[k], line.wordCut[k] + CodestyleStyle.cutFade),
  ];
  if (_inAny(cuts, t)) return 'Reduce Motion sleeps through the highlight hand-over';
  final chips = [
    for (final line in p.lines)
      for (final c in line.chips) (line.glyphs[c.glyph].reveal, line.glyphs[c.glyph].reveal + 0.08),
  ];
  if (_inAny(chips, t)) return 'Reduce Motion sleeps through a chip fading in';
  final e = CodestyleStyle.lastEvent(p, shown);
  if (shown - e < 0.001 && t - _step < e + 0.001) return 'a 1 ms Reduce Motion glide caught mid-way';
  // The step `t > blinkStop` happens in the first frame past it (the one before may sit on it).
  if (t > p.blinkStop && t - _step <= p.blinkStop + 1e-9) return 'Reduce Motion sleeps through the caret dimming at the end';
  return null;
}

/// HyperspaceStyle: the stars stream and the camera sways at every t, but the demand sleeps
/// before the first word comes in and after the last one has gone.
String? _hyperspaceQuirk(HyperspacePrepared p, double t) {
  if (p.words.isEmpty) return null;
  final start = p.words.first.enterStart - 0.06, end = p.words.last.exitStart + p.words.last.exitDur + 0.34;
  return t < start + _step || t > end ? 'the starfield streams outside the lyrics' : null;
}

/// OrbitFX: the stars twinkle, the rings shimmer and the camera drifts at every t, but its
/// spans only cover the lines.
String? _outsideSpansQuirk(EffectLayout p, double t) {
  if (p.spans.isEmpty) return null;
  final last = p.spans.map((s) => s.to).reduce(math.max);
  return t < p.spans.first.from + _step || t > last ? 'the scene twinkles outside the lines' : null;
}

/// The Mac's Effects demand drops the ambient 120 fps floor under Reduce Motion, leaving the
/// spans, but word light keeps changing after a word's span: Aurora's lyric energy decays for
/// 6 × 0.72 s after each word (it drives the curtains and waves).
String? _auroraQuirk(EffectLayout p, double t, MacEnv env) {
  if (!env.reduceMotion) return null;
  final words = [for (final l in p.lines) ...l.words];
  return _inAny([for (final w in words) (w.start, w.start + 0.72 * 6)], t) ? 'Reduce Motion: lyric energy decays past the word spans' : null;
}

/// Rain's letter and band glows (`exp(-age / 0.55)` up to 2.5 s after a letter, and
/// `exp(-age / 0.9)` with no cutoff) and Halo's ribbons (settling until `end + 1.05`, `fresh`
/// with no cutoff) keep fading after the spans, which Reduce Motion leaves without an ambient
/// floor. [tail] is how long after a word's end a fade still changes a pixel.
String? _glowQuirk(EffectLayout p, double t, MacEnv env, double tail) {
  if (!env.reduceMotion) return null;
  final words = [for (final l in p.lines) ...l.words];
  return _inAny([for (final w in words) (w.start, w.end + tail)], t) ? 'Reduce Motion: word glows fade past the word spans' : null;
}

/// InkFX: fibre tendrils grow until `end + dry + 0.4`, each word dries until `end + 2.4` and the
/// line until `lastWordEnd + 2.8`, past the creep span that ends at
/// `start + max(creep, duration + dry)`.
String? _inkQuirk(EffectLayout p, double t) {
  double spanEnd(EWord w) => w.start + math.max(InkStyle.creep, math.max(w.end - w.start, 0.1) + InkStyle.dry);
  final drying = [
    for (final l in p.lines) ...[
      for (final w in l.words) (spanEnd(w), w.end + 2.4),
      if (l.words.isNotEmpty) (spanEnd(l.words.last), l.lastWordEnd + 2.8),
    ],
  ];
  return _inAny(drying, t) ? 'ink keeps drying past the creep span' : null;
}

/// ConstructionStyle: the skyline twinkles and the cranes sway at every t, but with motion on the
/// demand only covers them while a line is up; and the crane hooks bob
/// (`0.06 * sin(t * 0.5 + phase)`) even under Reduce Motion, which sleeps between events.
/// Allowed only before the first line's first event and after the last one, where the Mac sleeps.
String? _constructionQuirk(_Frames f, MacEnv env, double shown) {
  if (!_outsideSong(f.demand, shown)) return null;
  return env.reduceMotion ? 'the crane hooks bob under Reduce Motion' : 'the site moves with no line up';
}

/// Whether the frame shown at `shown` sleeps before the song's first event or after its last.
bool _outsideSong(FrameDemand Function(double t) demand, double shown) {
  final first = (demand(-1e9) as FrameIdle).until;
  final d = demand(shown);
  return d is FrameIdle && (d.until == null || d.until == first);
}

/// StainedGlassStyle: the dust drifts and the god-ray sways with t, but the demand sleeps before
/// the first line and after the last one is gone. With Reduce Motion the window light still
/// follows the song energy, which decays for 2.5 s after each word starts, past the word's busy
/// span (`end + 0.55`).
String? _stainedGlassQuirk(_Frames f, MacEnv env, double shown, double t) {
  if (!env.reduceMotion) return _outsideSong(f.demand, shown) ? 'the dust drifts with no line up' : null;
  return _inAny([for (final w in _words) (w.start, w.start + 2.5)], t)
      ? 'Reduce Motion: the window light fades with the song energy'
      : null;
}
