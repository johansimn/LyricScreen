import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/demo_content.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle, MacShownFrame, macDemandDue, macStableHash;

/// Slime: every word is a body of glossy, translucent goo. A bead of slime condenses out of
/// nothing where each letter will be, swells and merges with its neighbours, and the letters
/// inflate out of the beads from the bottom up, webbed together while they pull apart; the word
/// settles with a viscous wobble. On release gravity takes over: the letters slump and run down,
/// each stem at its own pace, thinning as they stretch until they tear, while the slime gathers
/// into drops at their feet whose necks thin until they snap and the drops fall away.
///
/// Flutter twin of the macOS `SlimeStyle`. The Mac builds each word's signed-distance field once
/// (a chamfer transform of its glyphs, softened, with bubbles, beads and drip sites) and shades
/// the field on the CPU per frame while the word changes. Here the field is built once per word on
/// a background isolate and packed into a texture, and `shaders/slime.frag` evaluates the same
/// shape over time and the same shading on the GPU. Until a word's field is ready it is drawn as
/// plain text in the slime colour. Frames are a pure function of song time.
class SlimeStage extends StatefulWidget {
  const SlimeStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<SlimeStage> createState() => _SlimeStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugSlimeFrames(EffectStageArgs args) {
  final p = _slimePrepared(args);
  final rm = args.settings.reduceMotion;
  return (
    paint: (canvas, size, t) => _SlimePainter(p, t, rm, MacShownFrame()).paint(canvas, size),
    demand: (t) => p.demand(t, reduceMotion: rm),
  );
}

class _SlimeStageState extends State<SlimeStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final p = _slimePrepared(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _SlimePainter(p, args.time, args.settings.reduceMotion, _shown),
        ),
      ),
    );
  }
}

// MARK: - Timing (SlimeStyle statics)

/// Beads start to condense this long before a word is sung.
const double _lead = 0.55;
const double _wobbleTime = 1.3;

/// The letters run and tear over this long; their drops let go on the way.
const double _meltTime = 0.9;

/// Falling drops accelerate at this many em per second².
const double _gravity = 9.0;

/// A torn thread snaps back up this fast.
const double _recoil = 0.2;

/// Every drop has let go and its thread has snapped back this long after the melt began.
const double _meltEnd = _meltTime * 0.95 + _recoil + 0.02;

double _step(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _pow(double x, double e) => x <= 0 ? 0 : math.pow(x, e).toDouble();

// MARK: - Fields

/// A hanging drop at one instant (px / em): its top, the neck radius there, the bulb's radius and
/// how far below the top the bulb hangs; `fall` is the time since it let go (or < 0).
class _Hang {
  const _Hang(this.x, this.top, this.r1, this.r2, this.len, this.fall);
  final double x, top, r1, r2, len, fall;
}

/// How a melting word runs (Swift `Field.Run`).
class _Run {
  _Run(this.melt, double cap, double em, this.phase)
      : strain = 0.62 * _pow(_step(0, 0.95, melt), 1.35),
        anchor = cap - 0.05 * em,
        sink = 0.5 * em * _pow(_step(0.12, 0.9, melt), 1.6),
        thin = 0.07 * _step(0.7, 1, melt),
        drain = 1.3 - 1.75 * _step(0.12, 1, melt),
        fat = _step(0.15, 0.55, melt) * (1 - _step(0.7, 1, melt));

  final double melt, phase;
  final double strain, anchor, sink, thin, drain, fat;

  double pace(double x, double em) {
    final u = x / em;
    return 0.9 + 0.32 * math.sin(u * 6.1 + phase) + 0.22 * math.sin(u * 13.7 + 1.9 * phase);
  }
}

/// One word's softened signed distance in em, packed for the shader, with its static goo.
class _Field {
  _Field(this.cols, this.rows, this.rect, this.em, this.base, this.cap, this.texture, this.beads, this.drips);

  final int cols, rows;

  /// Where the field sits in word-local coordinates (x from the word's left edge, y from its
  /// centre line).
  final Rect rect;
  final double em, base, cap;
  final ui.Image texture;

  /// Per letter: x, y (px, the ink's centre), radius (em), order (0...1).
  final Float64List beads;

  /// Per foot: x, y (px, the bottom of the ink), size (0...1), order (0...1).
  final Float64List drips;

  int get beadCount => beads.length ~/ 4;
  int get dripCount => drips.length ~/ 4;

  /// The drip sites of one occurrence of the word: the same feet, their own timing and size.
  List<(double, double, double, double)> dripsFor(int salt) {
    return [
      for (var i = 0; i < dripCount; i++)
        () {
          final (a, b, _) = fxHash3(i, 0, 0, salt);
          return (
            drips[i * 4],
            drips[i * 4 + 1],
            math.min(1.0, math.max(0.2, drips[i * 4 + 2] + (b - 0.5) * 0.4)),
            (drips[i * 4 + 3] + a) * 0.5,
          );
        }(),
    ];
  }

  /// A drip at a letter's foot riding the run (Swift `Field.drip`).
  _Hang? drip((double, double, double, double) d, _Run run) {
    final (dx, dy, size, order) = d;
    final m = run.melt;
    final start = 0.1 + 0.22 * order;
    final snap = 0.66 + 0.26 * order;
    if (m <= start) return null;
    final s = run.strain * run.pace(dx, em);
    final top = run.anchor + run.sink + (dy - run.anchor) * (1 + s) - 0.01 * em;
    final reach = math.min(0.1 + 0.2 * size, (rows - 2 - top) / em - 0.1);
    if (reach <= 0.02) return null;
    final bulb = (0.032 + 0.04 * size) * _step(start, start + 0.3, m);
    if (m < snap) {
      final h = _step(start, snap, m);
      final neck = bulb * (0.72 - 0.6 * _step(0.55, 1, h));
      return _Hang(dx, top, neck, bulb, reach * _pow(h, 1.3), -1);
    }
    final fall = (m - snap) * _meltTime;
    final back = 1 - _step(0, _recoil, fall);
    final neck = bulb * 0.14 * back - 0.02 * (1 - back);
    return _Hang(dx, top, neck, neck + bulb * 0.35 * back, reach * 0.45 * back, fall);
  }

  /// A letter's bead while the word condenses (Swift `Field.bead`).
  _Hang bead(int i, double grow) {
    final bx = beads[i * 4], by = beads[i * 4 + 1], br = beads[i * 4 + 2], order = beads[i * 4 + 3];
    final on = _step(order * 0.3, order * 0.3 + 0.4, grow);
    final r = (br + 0.03) * on - 0.03;
    final y = by + 0.14 * em * (1 - _step(0, 0.7, grow));
    final quiver = 1 + 0.16 * math.sin(grow * 17 + order * 6.3) * (1 - grow);
    return _Hang(bx, y, r, r, quiver * quiver, -1);
  }
}

/// Raw inputs for the isolate: the word's alpha coverage (rows top first) and its geometry.
class _FieldJob {
  const _FieldJob(this.alpha, this.cols, this.rows, this.em, this.base, this.cap, this.left, this.right, this.widthEm,
      this.seed, this.spans);
  final Uint8List alpha;
  final int cols, rows;
  final double em, base, cap, left, right, widthEm;
  final int seed;

  /// Letter advance spans in px: x0, x1 pairs.
  final Int32List spans;
}

class _FieldResult {
  const _FieldResult(this.pixels, this.beads, this.drips);
  final Uint8List pixels;
  final Float64List beads, drips;
}

const double _kRange = 4.0; // matches kRange in slime.frag

/// Surface unevenness in em at (u, v) em (Swift `Field.lumps`).
double _lumps(double u, double v) =>
    0.0017 * (math.sin(u * 9.7 + v * 4.1) + math.sin(v * 12.3 - u * 5.3 + 1.3) + math.sin((u + v) * 7.1 + 2.9));

void _clampBorder(Float64List d, int w, int h) {
  for (var x = 0; x < w; x++) {
    d[x] = d[w + x];
    d[(h - 1) * w + x] = d[(h - 2) * w + x];
  }
  for (var y = 0; y < h; y++) {
    d[y * w] = d[y * w + 1];
    d[y * w + w - 1] = d[y * w + w - 2];
  }
}

/// A separable [1 4 6 4 1] / 16 blur, edges clamped.
void _soften(Float64List d, int w, int h) {
  final t = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    final r = y * w;
    for (var x = 0; x < w; x++) {
      final a = d[r + math.max(x - 2, 0)] + d[r + math.min(x + 2, w - 1)];
      final b = d[r + math.max(x - 1, 0)] + d[r + math.min(x + 1, w - 1)];
      t[r + x] = (a + 4 * b + 6 * d[r + x]) / 16;
    }
  }
  for (var y = 0; y < h; y++) {
    final y0 = math.max(y - 2, 0) * w, y1 = math.max(y - 1, 0) * w;
    final y3 = math.min(y + 1, h - 1) * w, y4 = math.min(y + 2, h - 1) * w;
    final r = y * w;
    for (var x = 0; x < w; x++) {
      d[r + x] = (t[y0 + x] + t[y4 + x] + 4 * (t[y1 + x] + t[y3 + x]) + 6 * t[r + x]) / 16;
    }
  }
}

/// The Mac's field build (Swift `Field.init`): a two-pass chamfer transform, signed and in em,
/// softened with surface lumps; bubbles; one bead per letter; drip sites at the letters' feet.
/// Runs off the UI thread.
_FieldResult _buildField(_FieldJob job) {
  final w = job.cols, h = job.rows, em = job.em;
  final px = job.alpha;
  final d = Float64List(w * h)..fillRange(0, w * h, 10000);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final k = y * w + x;
      final a = px[k];
      if (a != 0 && a != 255 || px[k - 1] != a || px[k + 1] != a || px[k - w] != a || px[k + w] != a) {
        d[k] = (a / 255 - 0.5).abs();
      }
      final edge = math.min(d[k - 1], d[k - w]) + 1;
      final diag = math.min(d[k - w - 1], d[k - w + 1]) + 1.4142;
      d[k] = math.min(d[k], math.min(edge, diag));
    }
  }
  for (var y = h - 2; y >= 1; y--) {
    for (var x = w - 2; x >= 1; x--) {
      final k = y * w + x;
      d[k] = math.min(d[k], math.min(math.min(d[k + 1], d[k + w]) + 1, math.min(d[k + w - 1], d[k + w + 1]) + 1.4142));
    }
  }
  for (var k = 0; k < w * h; k++) {
    d[k] = (px[k] >= 128 ? -d[k] : d[k]) / em;
  }
  _clampBorder(d, w, h);
  // Two small binomial blurs round off the chamfer's facets, so highlights glide smoothly.
  _soften(d, w, h);
  _soften(d, w, h);
  // A slight, slow unevenness of the surface, so the highlights wander like on real goo.
  for (var y = 0; y < h; y++) {
    final v = y / em;
    for (var x = 0; x < w; x++) {
      d[y * w + x] += _lumps(x / em, v);
    }
  }
  _clampBorder(d, w, h);

  var rng = FxRandom(job.seed, 0xB0BB1E);
  // Bubbles: a few beads of air held in the goo, a lit rim and a glint each.
  final bub = Float64List(w * h);
  final want = (job.widthEm * 2.2).floor() + 1;
  var placed = 0, tries = 0;
  while (placed < want && tries < want * 60) {
    tries++;
    final bx = rng.range(job.left, job.right);
    final by = rng.range(job.cap, job.base + 0.15 * em);
    final br = rng.range(0.013, 0.024) * em;
    final ix = bx.toInt(), iy = by.toInt();
    if (!(ix > 0 && iy > 0 && ix < w - 1 && iy < h - 1 && d[iy * w + ix] < -(br / em + 0.014))) continue;
    placed++;
    for (var y = math.max(0, (by - br - 2).toInt()); y <= math.min(h - 1, (by + br + 2).toInt()); y++) {
      for (var x = math.max(0, (bx - br - 2).toInt()); x <= math.min(w - 1, (bx + br + 2).toInt()); x++) {
        final dx = (x - bx) / br, dy = (y - by) / br;
        final r = math.sqrt(dx * dx + dy * dy);
        if (r >= 1.1) continue;
        final ring = _step(0.6, 0.92, r) * (1 - _step(0.92, 1.08, r)) * 0.32;
        final sx = dx + 0.34, sy = dy + 0.4;
        final spot = 0.85 * (1 - _step(0, 0.36, math.sqrt(sx * sx + sy * sy)));
        final v = ring + spot;
        final k = y * w + x;
        if (v.abs() > bub[k].abs()) bub[k] = v;
      }
    }
  }

  // One bead per letter, holding as much slime as its ink, centred on the ink.
  var spans = <(int, int)>[
    for (var i = 0; i + 1 < job.spans.length; i += 2) (math.max(0, job.spans[i]), math.min(w - 1, job.spans[i + 1])),
  ];
  while (spans.length > 14) {
    // Long words: neighbours share a bead.
    final merged = <(int, int)>[];
    var i = 0;
    while (i < spans.length) {
      if (i + 1 < spans.length) {
        merged.add((spans[i].$1, spans[i + 1].$2));
        i += 2;
      } else {
        merged.add(spans[i]);
        i += 1;
      }
    }
    spans = merged;
  }
  // Beads and drips draw from their own streams, so a slightly different raster (and with it
  // a different number of bubble tries) cannot reshuffle them.
  rng = FxRandom(job.seed, 0xBEAD5);
  final beads = <double>[];
  for (final (x0, x1) in spans) {
    if (x1 <= x0) continue;
    var area = 0.0, sx = 0.0, sy = 0.0;
    for (var y = 0; y < h; y++) {
      for (var x = x0; x <= x1; x++) {
        if (px[y * w + x] < 128) continue;
        area += 1;
        sx += x;
        sy += y;
      }
    }
    if (area <= 4) continue;
    final r = math.sqrt(area / math.pi) / em;
    beads.addAll([sx / area, sy / area, r.clamp(0.07, 0.26), rng.unit()]);
  }

  // Small drips hang from the low points of the letters: their feet and descenders.
  final bottom = Float64List(w);
  for (var x = 0; x < w; x++) {
    var y = h - 1;
    while (y >= 0 && px[y * w + x] < 128) {
      y--;
    }
    bottom[x] = y.toDouble();
  }
  final sites = <(double, double)>[];
  for (final (x0, x1) in spans) {
    if (x1 <= x0) continue;
    var low = -1.0;
    for (var x = x0; x <= x1; x++) {
      low = math.max(low, bottom[x]);
    }
    if (low <= 0) continue;
    final parts = (x1 - x0) > 0.32 * em ? 2 : 1;
    for (var part = 0; part < parts; part++) {
      final a = x0 + (x1 - x0) * part ~/ parts;
      final b = x0 + (x1 - x0) * (part + 1) ~/ parts;
      var best = -1;
      var depth = -1.0;
      for (var x = a; x <= b; x++) {
        if (bottom[x] > depth) {
          depth = bottom[x];
          best = x;
        }
      }
      if (best >= 0 && depth >= low - 0.05 * em && (sites.isEmpty || (sites.last.$1 - best).abs() > 0.1 * em)) {
        sites.add((best.toDouble(), depth));
      }
    }
  }
  rng = FxRandom(job.seed, 0xD819);
  final drips = <double>[];
  for (final s in sites) {
    if (drips.length >= 16 * 4) break;
    drips.addAll([s.$1, s.$2, rng.range(0.3, 1), rng.unit()]);
  }

  final out = Uint8List(w * h * 4);
  for (var k = 0; k < w * h; k++) {
    final n = d[k].clamp(-_kRange, _kRange);
    final q = ((n + _kRange) / (2 * _kRange) * 65535).round().clamp(0, 65535);
    final j = k * 4;
    out[j] = q >> 8;
    out[j + 1] = q & 0xFF;
    out[j + 2] = (bub[k] / 1.2 * 255).round().clamp(0, 255);
    out[j + 3] = 255;
  }
  return _FieldResult(out, Float64List.fromList(beads), Float64List.fromList(drips));
}

/// Builds fields asynchronously and caches them per word, font and quality (Swift `Cache`).
class _FieldStore extends ChangeNotifier {
  final Map<String, _Field> _ready = <String, _Field>{};
  final Set<String> _pending = <String>{};
  final Map<String, ui.Image> images = <String, ui.Image>{};
  int _cost = 0;

  _Field? lookup(String key) => _ready[key];

  void request(String key, String text, GlyphLayout layout, double width, bool low) {
    if (_ready.containsKey(key) || _pending.contains(key)) return;
    _pending.add(key);
    unawaited(_build(key, text, layout, width, low).whenComplete(() => _pending.remove(key)));
  }

  void changed() => notifyListeners();

  Future<void> _build(String key, String text, GlyphLayout layout, double width, bool low) async {
    final fs = layout.fontSize;
    final shape = measureGlyphWord(text, layout.font);
    var bounds = Rect.zero;
    var any = false;
    for (final l in shape.letters) {
      if (!l.visible) continue;
      bounds = any ? bounds.expandToInclude(l.box) : l.box;
      any = true;
    }
    if (!any) return;
    final baseline = layout.baseline;
    final capTop = baseline - 0.71 * fs;
    final minX = math.min(bounds.left, 0.0) - 0.24 * fs;
    final maxX = math.max(bounds.right, width) + 0.24 * fs;
    final minY = math.min(bounds.top, capTop) - 0.2 * fs;
    final maxY = math.max(bounds.bottom, baseline) + 0.8 * fs;
    final box = Rect.fromLTRB(minX, minY, maxX, maxY);
    final scale = math.min(low ? 1.2 : 2.0, math.min((low ? 86 : 164) / fs, 2600 / box.width));
    final w = math.max(5, (box.width * scale).ceil());
    final h = math.max(5, (box.height * scale).ceil());
    if (w * h >= 2400000) return;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.scale(scale);
    canvas.translate(-box.left, -box.top);
    paintGlyphText(canvas, text, layout.font, Offset.zero, layout.baseline);
    final pic = rec.endRecording();
    final img = pic.toImageSync(w, h);
    pic.dispose();
    final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    if (bytes == null) return;
    final rgba = bytes.buffer.asUint8List();
    final alpha = Uint8List(w * h);
    for (var k = 0; k < w * h; k++) {
      alpha[k] = rgba[k * 4 + 3];
    }
    final em = fs * scale;
    final spans = Int32List(shape.letters.length * 2);
    var n = 0;
    for (final l in shape.letters) {
      if (l.x1 <= l.x0) continue;
      spans[n++] = ((l.x0 - box.left) * scale).toInt();
      spans[n++] = ((l.x1 - box.left) * scale).toInt();
    }
    final job = _FieldJob(alpha, w, h, em, (baseline - box.top) * scale, (capTop - box.top) * scale, -box.left * scale,
        (width - box.left) * scale, width / fs, macStableHash(text), Int32List.sublistView(spans, 0, n));
    final _FieldResult built;
    try {
      built = await Isolate.run(() => _buildField(job));
    } catch (_) {
      return;
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(built.pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
    final texture = await done.future;
    final rect = Rect.fromLTWH(box.left, box.top, w / scale, h / scale);
    _ready[key] = _Field(w, h, rect, em, job.base, job.cap, texture, built.beads, built.drips);
    _cost += w * h;
    // Keep about 24 MB of fields, like the Mac's NSCache limit.
    while (_cost > 6 << 20 && _ready.length > 1) {
      final oldKey = _ready.keys.first;
      final old = _ready.remove(oldKey)!;
      _cost -= old.cols * old.rows;
      old.texture.dispose();
      images.removeWhere((k, v) {
        if (!k.endsWith('|$oldKey')) return false;
        v.dispose();
        return true;
      });
    }
    notifyListeners();
  }
}

final _FieldStore _fields = _FieldStore();

ui.FragmentProgram? _program;
_Slots? _slots;
bool _programRequested = false;

void _loadProgram() {
  if (_programRequested) return;
  _programRequested = true;
  ui.FragmentProgram.fromAsset('shaders/slime.frag').then((p) {
    try {
      _slots = _Slots(p);
      _program = p;
    } catch (_) {}
    _fields.changed();
  }, onError: (Object _) {});
}

/// The float offsets of the shader's uniforms, by name.
class _Slots {
  _Slots(ui.FragmentProgram p) {
    final s = p.fragmentShader();
    int at(String name) => s.getUniformFloat(name).shaderIndex;
    size = at('uSize');
    em = at('uEm');
    lines = at('uLines');
    mode = at('uMode');
    grow = at('uGrow');
    run = at('uRun');
    run2 = at('uRun2');
    counts = at('uCounts');
    beads = at('uBeads');
    drips = at('uDrips');
    dripLen = at('uDripLen');
    light = at('uLight');
    core = at('uCore');
    glow = at('uGlowInk');
    sky = at('uSkyInk');
    s.dispose();
  }

  late final int size, em, lines, mode, grow, run, run2, counts, beads, drips, dripLen, light, core, glow, sky;
}

/// The colours of one word's goo (Swift `Inks`).
class _Inks {
  _Inks(Color ink, double heat)
      : light = _lift(ink, 0.32),
        core = Color.from(
            alpha: 1,
            red: ink.r + (ink.r * ink.r * 0.9 - ink.r) * 0.55,
            green: ink.g + (ink.g * ink.g * 0.9 - ink.g) * 0.55,
            blue: ink.b + (ink.b * ink.b * 0.9 - ink.b) * 0.55),
        glow = Color.from(
            alpha: 1,
            red: math.min(1, (ink.r + (1 - ink.r) * 0.12) * 1.08),
            green: math.min(1, (ink.g + (1 - ink.g) * 0.12) * 1.08),
            blue: math.min(1, (ink.b + (1 - ink.b) * 0.12) * 1.08)),
        sky = Color.from(alpha: 1, red: 1 + (ink.r - 1) * 0.22, green: 1 + (ink.g - 1) * 0.22, blue: 1 + (ink.b - 1) * 0.22),
        emit = heat * 0.18;

  static Color _lift(Color c, double t) =>
      Color.from(alpha: 1, red: c.r + (1 - c.r) * t, green: c.g + (1 - c.g) * t, blue: c.b + (1 - c.b) * t);

  final Color light, core, glow, sky;
  final double emit;
}

/// What a word looks like at one instant (Swift `Look`).
class _Look {
  const _Look({this.grow = 1, this.clock = -1, this.phase = 0, this.drips = const []});
  final double grow, clock, phase;
  final List<(double, double, double, double)> drips;
  double get melt => clock > 0 ? clock / _meltTime : 0;
}

/// Renders a field at [look] in [inks] with the shader, at the field's own resolution; mode 3
/// renders a free drop of radius 0.07 em on a [dropSide]-texel square.
ui.Image? _shade(_Field f, _Look look, _Inks inks, {int? dropSide}) {
  final program = _program, u = _slots;
  if (program == null || u == null) return null;
  final w = dropSide ?? f.cols, h = dropSide ?? f.rows;
  final sh = program.fragmentShader();
  void set(int at, List<double> v) {
    for (var i = 0; i < v.length; i++) {
      sh.setFloat(at + i, v[i]);
    }
  }

  final em = f.em;
  final growing = dropSide == null && look.grow < 1 && look.clock <= 0;
  final melting = dropSide == null && look.clock > 0;
  set(u.size, [w.toDouble(), h.toDouble()]);
  set(u.em, [em]);
  set(u.lines, [f.base, f.cap]);
  set(u.mode, [dropSide != null ? 3 : (growing ? 1 : (melting ? 2 : 0))]);
  var beadCount = 0, dripCount = 0;
  if (growing) {
    final gq = ((look.grow - 0.3) / 0.7).clamp(0.0, 1.0);
    final stretch = 0.45 + 0.55 * _pow(gq, 0.85);
    var reach = 0.0;
    for (var i = 0; i < f.beadCount && i < 14; i++) {
      final b = f.bead(i, look.grow);
      reach = math.max(reach, math.max(b.r1, b.r2));
      set(u.beads + 4 * i, [b.x, b.top, b.r1, b.len]);
      beadCount++;
    }
    set(u.grow, [gq, stretch, f.base - 0.3 * em, reach + 0.5]);
  } else {
    set(u.grow, [1, 1, f.base - 0.3 * em, 0.5]);
  }
  final run = _Run(look.melt, f.cap, em, look.phase);
  set(u.run, [run.strain, run.anchor, run.sink, run.thin]);
  set(u.run2, [run.drain, run.fat, run.melt, run.phase]);
  if (melting) {
    for (final d in look.drips) {
      final n = f.drip(d, run);
      if (n == null || !(n.r1 > -0.015 || n.r2 > 0.002) || dripCount >= 16) continue;
      set(u.drips + 4 * dripCount, [n.x, n.top, n.r1, n.r2]);
      set(u.dripLen + 4 * dripCount, [n.len, 0, 0, 0]);
      dripCount++;
    }
  }
  set(u.counts, [beadCount.toDouble(), dripCount.toDouble()]);
  // The light the goo lets through fades as it thins away.
  final gain = dropSide != null ? 1.0 : (1 + 2 * inks.emit) * (1 - _step(0.12, 0.5, look.melt));
  set(u.light, [inks.light.r, inks.light.g, inks.light.b, inks.emit]);
  set(u.core, [inks.core.r, inks.core.g, inks.core.b, gain]);
  set(u.glow, [inks.glow.r, inks.glow.g, inks.glow.b, 0]);
  set(u.sky, [inks.sky.r, inks.sky.g, inks.sky.b, 0]);
  sh.setImageSampler(0, f.texture);
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..shader = sh);
  final pic = rec.endRecording();
  final image = pic.toImageSync(w, h);
  pic.dispose();
  sh.dispose();
  return image;
}

// MARK: - Prepare

class _WordClock {
  const _WordClock(this.rise, this.formed, this.melt, this.salt);
  final double rise, formed, melt;
  final int salt;
}

class _LineClock {
  const _LineClock(this.words, this.end);
  final List<_WordClock> words;

  /// The last drop has left the screen.
  final double end;
}

class _SlimePrepared {
  _SlimePrepared(this.score, this.clocks, this.base, this.accent, this.night, this.low, this.fontKey);
  final MaterialScore score;
  final List<_LineClock> clocks;
  final Color base, accent, night;
  final bool low;
  final String fontKey;

  /// SlimeStyle.demand: animating from a line's enter until its last drop has fallen away; Reduce
  /// Motion keeps the MaterialLyrics fold.
  FrameDemand demand(double t, {required bool reduceMotion}) {
    if (reduceMotion) return score.demand(t, reduceMotion: true, lowPower: low);
    final i = fxLastIndex(score.starts, t);
    if (i >= 0) {
      for (var j = math.max(0, i - 2); j <= i; j++) {
        if (t < clocks[j].end) return FrameAnimating(low ? 60 : 120);
      }
    }
    return FrameIdle(i + 1 < score.starts.length ? score.starts[i + 1] : null);
  }
}

final Map<String, _SlimePrepared> _slimeCache = <String, _SlimePrepared>{};

Color _opaque(Color c) => c.withValues(alpha: 1);

/// Unsigned `x % m` of a 64-bit pattern (Swift `UInt64 % m`).
int _umod(int x, int m) => (2 * ((x >>> 1) % m) + (x & 1)) % m;

_SlimePrepared _slimePrepared(EffectStageArgs a) {
  _loadProgram();
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|${a.fullScreen}|'
      '${a.settings.font.name}|${c.highlight.argb}|${c.secondary.argb}|${bg?.shadow.argb}|${bg?.light.argb}';
  final hit = _slimeCache[key];
  if (hit != null) return hit;
  final fs = macEffectFontSize(84, a.canvas, preview: !a.fullScreen, sizeScale: a.settings.textScale);
  final font = macLyricFont(fs, a.settings.font.family);
  final layout = buildGlyphLayout(a.lyrics, font, maxRow: a.canvas.width * 0.81, lineSpacing: 1.24);
  final score = MaterialScore.build(a.lyrics, layout, a.canvas);
  // The goo takes the album's own hue at the saturation of slime; the default is lime-teal.
  final Color base;
  if (bg != null) {
    base = fxSaturated(_opaque(fxFromRgba(bg.light)), 0.6, 0.86);
  } else {
    base = fxMix(fxRgb(0.30, 0.84, 0.62), _opaque(fxFromRgba(c.secondary)), 0.10);
  }
  final accent = fxMix(fxMix(base, fxRgb(1, 1, 1), 0.40), _opaque(fxFromRgba(c.highlight)), 0.22);
  final night = fxMix(fxRgb(0.012, 0.028, 0.038), bg != null ? fxFromRgba(bg.shadow) : fxRgb(0.02, 0.06, 0.08), 0.42);
  // The demo song's ID is "style-preview" on the Mac (MacEnv.of).
  final seed = identical(a.lyrics, StyleSample.lyrics) ? macStableHash('style-preview') : fxSongSeed(a.lyrics);
  final baseline = layout.baseline;
  final clocks = <_LineClock>[];
  for (var li = 0; li < score.lines.length; li++) {
    final line = score.lines[li];
    final words = line.source.words;
    final n = words.length;
    final out = <_WordClock>[];
    for (var i = 0; i < n; i++) {
      final w = words[i];
      final formed = w.start + 0.02;
      final rise = math.min(math.max(line.enter, w.start - _lead), formed - 0.22);
      final stagger = n > 1 ? i / (n - 1) * math.min(0.2, 0.05 * (n - 1)) : 0.0;
      final (h1, _, _) = fxHash3(li, i, 0, 0x511E);
      final melt = math.max(formed + 0.3, line.release - 0.1 + stagger + 0.04 * h1);
      out.add(_WordClock(rise, formed, melt, seed + li * 131 + i));
    }
    // Drops fall from the lowest row until they leave the screen.
    final low = layout.rowY(line.source, line.source.rows - 1, 0) + baseline;
    final drop = (a.canvas.height - score.center.dy) / line.scale - low;
    final fall = math.min(2.0, math.sqrt(2 * math.max(drop, fs) / (_gravity * fs)) + 0.12);
    var last = line.gone;
    if (out.isNotEmpty) last = out.map((w) => w.melt).reduce(math.max);
    clocks.add(_LineClock(out, math.max(line.gone, last + _meltTime * 0.92 + fall)));
  }
  final built = _SlimePrepared(score, clocks, base, accent, night, a.preview, '${font.key}|${a.preview}');
  if (_slimeCache.length >= 3) _slimeCache.remove(_slimeCache.keys.first);
  _slimeCache[key] = built;
  return built;
}

/// Each line's fold, for tests: (enter, ready, release, gone).
@visibleForTesting
List<({double enter, double ready, double release, double gone})> debugSlimeSchedule(EffectStageArgs args) {
  final p = _slimePrepared(args);
  return [for (final l in p.score.lines) (enter: l.enter, ready: l.ready, release: l.release, gone: l.gone)];
}

/// Whether a word's distance field has been built (tests wait for it).
@visibleForTesting
bool debugSlimeFieldReady(EffectStageArgs args, String word) {
  final p = _slimePrepared(args);
  return _fields.lookup('$word|${p.fontKey}') != null;
}

// MARK: - Painting

class _SlimePainter extends CustomPainter {
  _SlimePainter(this.p, this.t, this.rm, this.shown) : super(repaint: _fields);

  final _SlimePrepared p;
  final double t;
  final bool rm;
  final MacShownFrame shown;

  @override
  bool shouldRepaint(covariant _SlimePainter old) {
    if (old.p != p || old.rm != rm) return true;
    // The Mac's frame driver: sleep while SlimeStyle.demand says nothing moves. A word's field
    // arriving still repaints through `_fields`.
    final last = shown.t;
    return last == null || macDemandDue((at) => p.demand(at, reduceMotion: rm), rm, last, t);
  }

  /// The settled word, cached: plain and lit.
  ui.Image? _settled(_Field f, String fieldKey, bool lit) {
    final id = '${lit ? 1 : 0}|$fieldKey';
    final hit = _fields.images[id];
    if (hit != null) return hit;
    final image = _shade(f, const _Look(), _Inks(lit ? p.accent : p.base, lit ? 1 : 0));
    if (image != null) _fields.images[id] = image;
    return image;
  }

  /// The shaded drop sprite for a field's resolution, cached.
  (ui.Image, Rect)? _dropArt(_Field f) {
    const r = 0.07;
    final side = (2 * (r + 0.18) * f.em).ceil() | 1;
    final pt = side / f.em / r;
    final rect = Rect.fromLTWH(-pt / 2, -pt / 2, pt, pt);
    final id = 'drop|${f.em}|${p.base.toARGB32()}|$fontKeyOf';
    final hit = _fields.images[id];
    if (hit != null) return (hit, rect);
    final image = _shade(f, const _Look(), _Inks(p.base, 0), dropSide: side);
    if (image == null) return null;
    _fields.images[id] = image;
    return (image, rect);
  }

  String get fontKeyOf => p.fontKey;

  void _image(Canvas canvas, ui.Image image, Rect dst, double alpha) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, fxClamp01(alpha)),
    );
  }

  void _drawSettled(Canvas canvas, _Field f, String fieldKey, double heat, double alpha) {
    if (heat < 0.999) {
      final image = _settled(f, fieldKey, false);
      if (image != null) _image(canvas, image, f.rect, alpha);
    }
    if (heat > 0.001) {
      final image = _settled(f, fieldKey, true);
      if (image != null) _image(canvas, image, f.rect, alpha * heat);
    }
  }

  /// Drops that have let go fall on their own, stretched along their speed.
  void _drawDrops(Canvas canvas, _Field f, _Look look, double fs) {
    if (look.clock <= 0) return;
    final art = _dropArt(f);
    if (art == null) return;
    final (image, unit) = art;
    final scale = f.em / fs;
    final run = _Run(look.melt, f.cap, f.em, look.phase);
    for (final d in look.drips) {
      final n = f.drip(d, run);
      if (n == null || n.fall <= 0) continue;
      final fall = n.fall;
      final reach = math.min(0.1 + 0.2 * d.$3, (f.rows - 2 - n.top) / f.em - 0.1);
      final r = (0.032 + 0.04 * d.$3) * fs;
      final speed = 0.6 + _gravity * fall;
      final drop = (0.6 * fall + 0.5 * _gravity * fall * fall) * fs;
      final x = f.rect.left + n.x / scale;
      final y = f.rect.top + n.top / scale + reach * fs + drop;
      final stretch = 1 + math.min(0.5, 0.045 * speed);
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(r / math.sqrt(stretch), r * stretch);
      _image(canvas, image, unit, 1);
      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    final score = p.score;
    final l = score.layout;
    final fs = l.fontSize;
    final baseline = l.baseline;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(score.center, math.max(size.width, size.height) * 0.68,
            [fxMix(p.night, p.base, 0.12), p.night, fxRgb(0.004, 0.008, 0.016)], const [0, 0.5, 1]),
    );
    final current = fxLastIndex(score.starts, t);
    // Build the fields of the lines on stage and the next one ahead of their onsets.
    for (var j = math.max(0, current - 2); j <= math.min(score.lines.length - 1, current + 1); j++) {
      for (final w in score.lines[j].source.words) {
        _fields.request('${w.text}|${p.fontKey}', w.text, l, w.width, p.low);
      }
    }
    if (current < 0) {
      canvas.restore();
      return;
    }
    for (var li = math.max(0, current - 2); li <= current; li++) {
      final line = score.lines[li];
      final clock = p.clocks[li];
      if (t >= (rm ? line.gone : clock.end)) continue;
      canvas.save();
      canvas.translate(score.center.dx, score.center.dy);
      canvas.scale(line.scale, line.scale);
      final words = line.source.words;
      for (var i = 0; i < words.length; i++) {
        final w = words[i];
        final c = clock.words[i];
        final heat = fxSmoothstep(w.start - 0.07, w.start + 0.07, t) * (1 - fxSmoothstep(w.end, w.end + 0.24, t));
        final y = l.rowY(line.source, w.row, 0);
        final fieldKey = '${w.text}|${p.fontKey}';
        final f = _fields.lookup(fieldKey);
        final ready = f != null && _program != null;
        if (rm) {
          final a = fxSmoothstep(w.start - 0.4, w.start - 0.05, t) * (1 - fxSmoothstep(line.release, line.gone, t));
          if (a <= 0.002) continue;
          canvas.save();
          canvas.translate(w.x, y);
          if (ready) {
            _drawSettled(canvas, f, fieldKey, heat, a);
          } else {
            paintGlyphText(canvas, w.text, l.font, Offset.zero, baseline, color: fxAlpha(fxMix(p.base, p.accent, heat), a));
          }
          canvas.restore();
          continue;
        }
        if (t < c.rise) continue;
        canvas.save();
        canvas.translate(w.x, y);
        final look = _Look(
          grow: ((t - c.rise) / (c.formed - c.rise)).clamp(0.0, 1.0),
          clock: t - c.melt,
          phase: _umod(c.salt, 997) * 0.37,
          drips: ready && t > c.melt
              ? () {
                  final all = f.dripsFor(c.salt);
                  return p.low ? [for (var k = 0; k < all.length; k += 2) all[k]] : all;
                }()
              : const [],
        );
        if (ready && t > c.melt) _drawDrops(canvas, f, look, fs);
        if (t - c.melt >= _meltEnd) {
          canvas.restore();
          continue;
        }
        // A viscous wobble once the word has formed: it squashes and stretches about its feet.
        final age = t - c.formed;
        if (age > 0 && age < _wobbleTime) {
          final sy = 1 + 0.07 * math.exp(-age / 0.26) * math.sin(2 * math.pi * 2.7 * age);
          canvas.translate(w.width / 2, baseline);
          canvas.scale(1 - 0.5 * (sy - 1), sy);
          canvas.translate(-w.width / 2, -baseline);
        }
        if (!ready) {
          // The field is still being built (or the GPU has no shader support): the formed word as
          // plain text in the slime colour, fading in with its growth.
          final a = look.grow * look.grow * (1 - _step(0, 0.6, look.melt));
          if (a > 0.002) {
            paintGlyphText(canvas, w.text, l.font, Offset.zero, baseline, color: fxAlpha(fxMix(p.base, p.accent, heat), a));
          }
        } else if (look.grow >= 1 && look.clock <= 0) {
          _drawSettled(canvas, f, fieldKey, heat, 1);
        } else {
          final image = _shade(f, look, _Inks(fxMix(p.base, p.accent, heat), heat));
          if (image != null) {
            _image(canvas, image, f.rect, 1);
            image.dispose();
          }
        }
        canvas.restore();
      }
      canvas.restore();
    }
    canvas.restore();
  }
}
