import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameDemand, MacShownFrame, macDemandDue;

/// Slime: a pool of liquid at the centre flows into the lyrics and draws them back in. The same
/// signed-distance surface describes the pool, its necks and the final letterforms, and shading
/// follows the changing normal, even between words.
///
/// Flutter twin of the macOS `SlimeStyle` (1.1.27). The Mac fills a grayscale bitmap with each
/// word's glyphs, runs a two-pass chamfer distance transform over it and shades the field on the
/// CPU every frame. Here the distance field is built once per word on a background isolate and
/// packed into a texture, and `shaders/slime.frag` does the per-pixel shading on the GPU with
/// the same formulas (the pool's distance is analytic, as on the Mac). Until a word's field is
/// ready it is drawn as plain text in the slime colour. Frames are a pure function of song time.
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
    paint: (canvas, size, t) => _SlimePainter(p, t, rm, args.preview, MacShownFrame()).paint(canvas, size),
    demand: (t) => p.score.demand(t, reduceMotion: rm, lowPower: args.preview),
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
          painter: _SlimePainter(p, args.time, args.settings.reduceMotion, args.preview, _shown),
        ),
      ),
    );
  }
}

// MARK: - Fields

/// One word's distance field, packed for the shader.
class _Field {
  _Field(this.cols, this.rows, this.rect, this.em, this.texture);

  final int cols, rows;

  /// Where the field sits in word-local coordinates (x from the word's left edge, y from its
  /// centre line).
  final Rect rect;
  final double em;
  final ui.Image texture;
}

/// Raw inputs for the isolate: the alpha coverage of the word, rows top first.
class _FieldJob {
  const _FieldJob(this.alpha, this.cols, this.rows);
  final Uint8List alpha;
  final int cols, rows;
}

const double _kRange = 16.0; // matches kRange in slime.frag

/// The Mac's two-pass chamfer transform, signed (negative inside), packed into RG 16-bit fixed
/// point in em units. Runs off the UI thread.
Uint8List _buildFieldPixels(_FieldJob job, double em) {
  final w = job.cols, h = job.rows;
  final px = job.alpha;
  final d = Float32List(w * h)..fillRange(0, w * h, 10000);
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
  final out = Uint8List(w * h * 4);
  for (var k = 0; k < w * h; k++) {
    var v = d[k];
    if (px[k] >= 128) v = -v;
    final n = (v / math.max(1.0, em)).clamp(-_kRange, _kRange);
    final q = ((n + _kRange) / (2 * _kRange) * 65535).round().clamp(0, 65535);
    final j = k * 4;
    out[j] = q >> 8;
    out[j + 1] = q & 0xFF;
    out[j + 2] = 0;
    out[j + 3] = 255;
  }
  return out;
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
    final union = bounds.expandToInclude(Rect.fromLTWH(0, -0.51 * fs, width, fs * 1.02));
    final box = Rect.fromLTRB(union.left - fs * 0.11, union.top - fs * 0.07, union.right + fs * 0.11, union.bottom + fs * 0.07);
    final scale = math.min(low ? 1.2 : 2.0, math.min((low ? 86 : 164) / fs, 2600 / box.width));
    final w = math.max(5, (box.width * scale).ceil());
    final h = math.max(5, (box.height * scale).ceil());
    if (w * h >= 1800000) return;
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
    final job = _FieldJob(alpha, w, h);
    final Uint8List pixels;
    try {
      pixels = await Isolate.run(() => _buildFieldPixels(job, em));
    } catch (_) {
      return;
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888, done.complete);
    final texture = await done.future;
    final rect = Rect.fromLTWH(box.left, box.top, w / scale, h / scale);
    _ready[key] = _Field(w, h, rect, em, texture);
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
bool _programRequested = false;

void _loadProgram() {
  if (_programRequested) return;
  _programRequested = true;
  ui.FragmentProgram.fromAsset('shaders/slime.frag').then((p) {
    _program = p;
    _fields.changed();
  }, onError: (Object _) {});
}

/// Renders a field at [progress] in [ink] with the shader, at the field's own resolution.
ui.Image? _shade(_Field f, double progress, Color ink) {
  final program = _program;
  if (program == null) return null;
  final shader = program.fragmentShader()
    ..setFloat(0, f.cols.toDouble())
    ..setFloat(1, f.rows.toDouble())
    ..setFloat(2, f.em)
    ..setFloat(3, progress)
    ..setFloat(4, ink.r)
    ..setFloat(5, ink.g)
    ..setFloat(6, ink.b)
    ..setImageSampler(0, f.texture);
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(Rect.fromLTWH(0, 0, f.cols.toDouble(), f.rows.toDouble()), Paint()..shader = shader);
  final pic = rec.endRecording();
  final image = pic.toImageSync(f.cols, f.rows);
  pic.dispose();
  shader.dispose();
  return image;
}

// MARK: - Prepare

class _SlimePrepared {
  const _SlimePrepared(this.score, this.base, this.accent, this.night, this.low, this.fontKey);
  final MaterialScore score;
  final Color base, accent, night;
  final bool low;
  final String fontKey;
}

final Map<String, _SlimePrepared> _slimeCache = <String, _SlimePrepared>{};

_SlimePrepared _slimePrepared(EffectStageArgs a) {
  _loadProgram();
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|'
      '${a.settings.font.name}|${c.highlight.argb}|${c.secondary.argb}|${bg?.shadow.argb}';
  final hit = _slimeCache[key];
  if (hit != null) return hit;
  final fs = macEffectFontSize(84, a.canvas, preview: !a.fullScreen, sizeScale: a.settings.textScale);
  final font = macLyricFont(fs, a.settings.font.family);
  final layout = buildGlyphLayout(a.lyrics, font, maxRow: a.canvas.width * 0.81, lineSpacing: 1.24);
  final score = MaterialScore.build(a.lyrics, layout, a.canvas);
  final secondary = fxOpaque(fxFromRgba(c.secondary));
  final highlight = fxOpaque(fxFromRgba(c.highlight));
  final base = fxMix(fxRgb(0.32, 0.83, 0.69), secondary, bg == null ? 0.12 : 0.40);
  final accent = fxMix(fxRgb(0.82, 1, 0.94), highlight, 0.24);
  final night = fxMix(fxRgb(0.013, 0.033, 0.046), bg != null ? fxOpaque(fxFromRgba(bg.shadow)) : fxRgb(0.02, 0.06, 0.08), 0.35);
  final built = _SlimePrepared(score, base, accent, night, a.preview, '${font.key}|${a.preview}');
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
  _SlimePainter(this.p, this.t, this.rm, this.lowPower, this.shown) : super(repaint: _fields);

  final _SlimePrepared p;
  final double t;
  final bool rm, lowPower;
  final MacShownFrame shown;

  @override
  bool shouldRepaint(covariant _SlimePainter old) {
    if (old.p != p || old.rm != rm || old.lowPower != lowPower) return true;
    // The Mac's frame driver: sleep while SlimeStyle.demand (MaterialLyrics) says nothing moves.
    // A word's field arriving still repaints through `_fields`.
    final last = shown.t;
    return last == null || macDemandDue((at) => p.score.demand(at, reduceMotion: rm, lowPower: lowPower), rm, last, t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    final score = p.score;
    final l = score.layout;
    final fs = l.fontSize;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(score.center, math.max(size.width, size.height) * 0.65,
            [fxMix(p.night, p.base, 0.13), p.night, fxRgb(0.005, 0.010, 0.022)], const [0, 0.5, 1]),
    );
    // Build the fields of the lines on stage and the next one ahead of their onsets.
    final current = fxLastIndex(score.starts, t);
    for (var j = math.max(0, current - 1); j <= math.min(score.lines.length - 1, current + 1); j++) {
      for (final w in score.lines[j].source.words) {
        _fields.request('${w.text}|${p.fontKey}', w.text, l, w.width, p.low);
      }
    }
    for (final line in score.active(t)) {
      if (t >= line.gone) continue;
      final (opening, closing) = line.progress(t);
      final spread = rm ? 1.0 : fxSmoothstep(0.055, 0.71, opening) * (1 - fxSmoothstep(0.27, 0.95, closing));
      final alpha = fxSmoothstep(0, 0.23, opening) * (1 - fxSmoothstep(0.78, 1, closing));
      if (alpha <= 0.001) continue;
      canvas.save();
      canvas.translate(score.center.dx, score.center.dy);
      canvas.scale(line.scale, line.scale);
      if (!rm) _reservoir(canvas, line, spread, opening, closing, alpha);
      final words = line.source.words;
      for (var i = 0; i < words.length; i++) {
        final w = words[i];
        final onset = fxSmoothstep(w.start - 0.44, w.start, t);
        final form = rm ? 1.0 : onset * fxSmoothstep(0.36, 0.97, opening) * (1 - fxSmoothstep(0, 0.53, closing));
        if (form <= 0.002) continue;
        final fieldKey = '${w.text}|${p.fontKey}';
        final field = _fields.lookup(fieldKey);
        final heat = fxSmoothstep(w.start - 0.07, w.start + 0.07, t) * (1 - fxSmoothstep(w.end, w.end + 0.24, t));
        final x = (w.x + w.width / 2) * spread;
        final y = l.rowY(line.source, w.row, 0) * spread;
        final waiting = (1 - onset) * (1 - closing);
        final wobble = rm ? 0.0 : math.sin(t * 2.2 + i * 1.7) * (1 - form) * fs * 0.032 * spread;
        final length = math.max(0.025, spread + (1 - spread) * 0.48 * math.min(1.0, fs / math.max(1.0, w.width)));
        canvas.save();
        canvas.translate(x, y + wobble);
        canvas.scale(length * (1 - 0.37 * waiting * spread), (0.34 + 0.66 * spread) * (1 - 0.58 * waiting * spread));
        canvas.translate(-w.width / 2, 0);

        void paintWord(Color ink, bool high, double opacity) {
          final a = fxClamp01(alpha * opacity);
          if (a <= 0.002) return;
          if (field == null || _program == null) {
            // The field is still being built (or the GPU has no shader support): the formed word as
            // plain text in the slime colour, fading in with its form.
            paintGlyphText(canvas, w.text, l.font, Offset.zero, l.baseline, color: fxAlpha(ink, a * form * form));
            return;
          }
          final stable = form == 1;
          final id = '${high ? 1 : 0}|$fieldKey';
          var image = stable ? _fields.images[id] : null;
          final fresh = image == null;
          image ??= _shade(field, form, ink);
          if (image == null) return;
          canvas.drawImageRect(
            image,
            Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
            field.rect,
            Paint()
              ..filterQuality = FilterQuality.medium
              ..color = Color.fromRGBO(0, 0, 0, a),
          );
          if (stable && fresh) {
            _fields.images[id] = image;
          } else if (fresh) {
            image.dispose();
          }
        }

        if (form == 1) {
          if (heat < 0.999) paintWord(p.base, false, 1);
          if (heat > 0.001) paintWord(p.accent, true, heat);
        } else {
          paintWord(fxMix(p.base, p.accent, heat), false, fxSmoothstep(0, 0.32, form));
        }
        canvas.restore();
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// One continuous pool feeds each row. Its left edge follows the syllables as they take shape,
  /// and the surface contracts to the centre on release.
  void _reservoir(Canvas canvas, MaterialLine line, double spread, double opening, double closing, double alpha) {
    final l = p.score.layout;
    final fs = l.fontSize;
    for (var row = 0; row < line.source.rows; row++) {
      final words = line.source.words.where((w) => w.row == row).toList();
      if (words.isEmpty) continue;
      final first = words.first, last = words.last;
      var left = first.x;
      final end = last.x + last.width;
      for (var i = 0; i < words.length; i++) {
        final w = words[i];
        final edge = i + 1 < words.length ? words[i + 1].x : end;
        left += (edge - w.x) * fxSmoothstep(w.start - 0.43, w.start - 0.07, t);
      }
      final release = fxSmoothstep(0.15, 0.57, closing);
      final fill = math.max(1 - fxSmoothstep(0.40, 0.80, opening), release);
      left += (first.x - left) * fill;
      final width = math.max(0.0, end - left);
      final fade = fxSmoothstep(0, 0.45 * fs, width);
      if (fade <= 0.002) continue;
      final shrink = fxSmoothstep(0, 0.18, opening) * (1 - fxSmoothstep(0.85, 1, closing));
      final rx = (width * spread * 0.5 + (1 - spread) * fs * 1.45) * shrink;
      final ry = fs * (0.13 + 0.19 * (1 - spread) + 0.055 * fill) * shrink;
      if (rx <= 0.01 || ry <= 0.01) continue;
      final center = Offset((left + end) * 0.5 * spread, l.rowY(line.source, row, 0) * spread);
      final a = alpha * fade;
      final body = Path(), crest = Path(), edgePath = Path();
      final phase = t * 2.3;
      for (var j = 0; j <= 112; j++) {
        final ang = j * math.pi / 56;
        final u = math.cos(ang);
        final f = 0.82 + 0.14 * math.cos(10 * u + phase) + 0.11 * math.sin(16 * u - phase * 0.7) + 0.065 * math.cos(24 * u + phase);
        final h = ry * (math.sin(ang) * f + 0.11 * math.sin(u * 9 + phase));
        final v = Offset(rx * u, h);
        if (j == 0) {
          body.moveTo(v.dx, v.dy);
        } else {
          body.lineTo(v.dx, v.dy);
        }
        if (j >= 56) {
          final point = Offset(v.dx * 0.996, v.dy * 0.80);
          if (j == 56) {
            crest.moveTo(point.dx, point.dy);
          } else {
            crest.lineTo(point.dx, point.dy);
          }
        } else {
          if (j == 0) {
            edgePath.moveTo(v.dx, v.dy);
          } else {
            edgePath.lineTo(v.dx, v.dy);
          }
        }
      }
      body.close();
      canvas.save();
      canvas.translate(center.dx, center.dy);
      final deep = fxMix(p.base, p.night, 0.72);
      final colors = [p.accent, p.base, deep, fxMix(p.base, deep, 0.43), p.accent];
      canvas.drawPath(
        body,
        Paint()
          ..shader = ui.Gradient.linear(
              Offset(0, -ry), Offset(0, ry), [for (final c in colors) fxAlpha(c, a)], const [0, 0.25, 0.5, 0.75, 1]),
      );
      final shine = 0.57 * rx * math.cos(phase * 0.63);
      canvas.drawPath(
        crest,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = fs * 0.022
          ..shader = ui.Gradient.radial(Offset(shine, 0), math.max(fs, rx * 0.70),
              [fxAlpha(const Color(0xFFFFFFFF), a), fxAlpha(p.accent, 0.16 * a), const Color(0x00000000)], const [0, 0.5, 1]),
      );
      canvas.drawPath(
        edgePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = fs * 0.009
          ..color = fxAlpha(p.base, 0.5 * a),
      );
      canvas.restore();
    }
  }
}
