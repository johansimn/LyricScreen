import 'package:material_ui/material_ui.dart';

import '../core/palette_fixtures.dart';
import '../core/style_catalog.dart';
import 'color_utils.dart';

/// Draws a demo cover from its [PaletteFixture] (base colour + coloured rectangles).
class AlbumCover extends StatelessWidget {
  const AlbumCover({
    super.key,
    required this.fixture,
    this.fallbackStyle,
    this.size = 52,
    this.radius = 12,
  });

  final PaletteFixture? fixture;
  final StyleID? fallbackStyle;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final f = fixture;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: f != null
            ? CustomPaint(painter: _CoverPainter(f), child: const SizedBox.expand())
            : _FallbackCover(style: fallbackStyle ?? StyleID.visual),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.fixture);
  final PaletteFixture fixture;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colorOfHex(fixture.base));
    for (final shape in fixture.shapes) {
      canvas.drawRect(
        Rect.fromLTWH(shape.x * size.width, shape.y * size.height, shape.w * size.width, shape.h * size.height),
        Paint()..color = colorOfHex(shape.hex),
      );
    }
  }

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) => oldDelegate.fixture != fixture;
}

class _FallbackCover extends StatelessWidget {
  const _FallbackCover({required this.style});
  final StyleID style;

  @override
  Widget build(BuildContext context) {
    final colors = style.backdropHex.map(colorOfHex).toList();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [colors[0], colors[1], colors[2]],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
    );
  }
}
