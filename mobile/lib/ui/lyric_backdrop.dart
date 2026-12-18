import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/style_catalog.dart';
import 'color_utils.dart';

/// The Mac's `FullScreenBackdrop`, used by the window stage, the tiles and Full Screen Lyrics:
/// the style's signature gradient (or the album-lit gradient when album colours are active), a
/// vignette so the edges fall away, and soft-light film grain. Maps keep their plain backdrop.
class LyricBackdrop extends StatelessWidget {
  const LyricBackdrop({
    super.key,
    required this.style,
    required this.album,
    this.child,
    this.showVignette = true,
  });

  final StyleID style;
  final AlbumBackground? album;
  final Widget? child;

  /// Kept for callers; the Mac draws the vignette on every non-map, non-Typeset backdrop.
  final bool showVignette;

  @override
  Widget build(BuildContext context) {
    final isMap = style == StyleID.map || style == StyleID.japanMap;
    final typeset = style == StyleID.typeset || style == StyleID.typesetInverted;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: CustomPaint(painter: _BackdropPainter(style: style, album: isMap ? null : album))),
        if (!isMap)
          IgnorePointer(child: FilmGrain(opacity: typeset ? 0.10 : 0.16)),
        ?child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({required this.style, required this.album});

  final StyleID style;
  final AlbumBackground? album;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = math.max(size.width, size.height);
    final isMap = style == StyleID.map || style == StyleID.japanMap;
    final typeset = style == StyleID.typeset || style == StyleID.typesetInverted;
    final a = album;
    if (typeset) {
      canvas.drawRect(rect, Paint()..color = typesetPaper(style, a));
      return;
    }
    if (a == null || isMap) {
      final c = style.backdropHex.map(colorOfHex).toList();
      canvas.drawRect(
          rect,
          Paint()
            ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [c[0], c[1]]));
      canvas.drawRect(
          rect,
          Paint()
            ..shader = ui.Gradient.radial(rect.bottomRight, 520, [c[2].withValues(alpha: 0.48), c[2].withValues(alpha: 0)]));
    } else {
      canvas.drawRect(
          rect,
          Paint()
            ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [a.surface.color, a.shadow.color]));
      canvas.drawRect(
          rect,
          Paint()
            ..shader = ui.Gradient.radial(
                rect.bottomRight, r * 0.85, [a.light.color.withValues(alpha: 0.5), a.light.color.withValues(alpha: 0)]));
    }
    if (!isMap) {
      // RadialGradient(colors: [.clear, .black.opacity(0.5)], startRadius: r * 0.2, endRadius: r * 0.75)
      canvas.drawRect(
          rect,
          Paint()
            ..shader = ui.Gradient.radial(
              rect.center,
              r * 0.75,
              const [Color(0x00000000), Color(0x00000000), Color(0x80000000)],
              const [0.0, 0.2 / 0.75, 1.0],
            ));
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.style != style || !_sameAlbum(old.album, album);

  static bool _sameAlbum(AlbumBackground? x, AlbumBackground? y) {
    if (identical(x, y)) return true;
    if (x == null || y == null) return false;
    return x.shadow == y.shadow && x.surface == y.surface && x.light == y.light;
  }
}

/// Paper for Typeset / Typeset Inverted, matching `TypesetStyle.colors(album:inverted:)`.
Color typesetPaper(StyleID style, AlbumBackground? album) {
  const dark = Color(0xFF0B0C0D);
  const light = Color(0xFFFBFAF8);
  final inverted = style == StyleID.typesetInverted;
  if (album == null) return inverted ? dark : light;
  if (inverted) return Color.lerp(dark, album.shadow.color, 0.56)!;
  return Color.lerp(light, album.light.color, 0.095)!;
}

/// The Mac's `FilmGrainView`: one static 1024² grain texture (the same SplitMix64 noise, blurred
/// with its four neighbours), tiled at one texel per device pixel and blended with soft light.
class FilmGrain extends StatefulWidget {
  const FilmGrain({super.key, this.opacity = 0.16});

  final double opacity;

  static ui.Image? _texture;
  static Future<ui.Image>? _loading;

  static Future<ui.Image> texture() {
    final ready = _texture;
    if (ready != null) return Future.value(ready);
    return _loading ??= _build().then((image) => _texture = image);
  }

  static Future<ui.Image> _build() {
    const side = 1024;
    const mask = side - 1;
    final noise = Uint8List(side * side);
    // SeededRandom(907, 3)
    var state = (907 + 3 * 0x9E3779B97F4A7C15);
    for (var i = 0; i < noise.length; i++) {
      state = (state + 0x9E3779B97F4A7C15);
      var z = state;
      z = ((z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9);
      z = ((z ^ (z >>> 27)) * 0x94D049BB133111EB);
      noise[i] = (z ^ (z >>> 31)) & 0xFF;
    }
    final rgba = Uint8List(side * side * 4);
    for (var y = 0; y < side; y++) {
      final below = ((y + 1) & mask) * side;
      final above = ((y - 1) & mask) * side;
      final row = y * side;
      for (var x = 0; x < side; x++) {
        final n = noise[above + x] + noise[below + x] + noise[row + ((x - 1) & mask)] + noise[row + ((x + 1) & mask)];
        final v = (5 * noise[row + x] + n + 511) ~/ 13;
        final o = (row + x) * 4;
        rgba[o] = v;
        rgba[o + 1] = v;
        rgba[o + 2] = v;
        rgba[o + 3] = 255;
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, side, side, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  @override
  State<FilmGrain> createState() => _FilmGrainState();
}

class _FilmGrainState extends State<FilmGrain> {
  ui.Image? _image = FilmGrain._texture;

  @override
  void initState() {
    super.initState();
    if (_image == null) {
      FilmGrain.texture().then((image) {
        if (mounted) setState(() => _image = image);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return CustomPaint(painter: _GrainPainter(image, dpr, widget.opacity), size: Size.infinite);
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.image, this.dpr, this.opacity);
  final ui.Image image;
  final double dpr;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = 1 / dpr;
    final matrix = Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.softLight
        ..color = Color.fromRGBO(0, 0, 0, opacity)
        ..filterQuality = FilterQuality.none
        ..shader = ImageShader(image, TileMode.repeated, TileMode.repeated, matrix),
    );
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.image != image || old.dpr != dpr || old.opacity != opacity;
}
