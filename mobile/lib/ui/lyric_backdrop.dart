import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/style_catalog.dart';
import 'color_utils.dart';

/// The stage backdrop. Uses album-lit gradients when a palette is active (like the macOS
/// `FullScreenBackdrop`), or the style's signature backdrop for manual colors and maps.
class LyricBackdrop extends StatelessWidget {
  const LyricBackdrop({
    super.key,
    required this.style,
    required this.album,
    required this.child,
    this.showVignette = true,
  });

  final StyleID style;
  final AlbumBackground? album;
  final Widget child;
  final bool showVignette;

  @override
  Widget build(BuildContext context) {
    if (style == StyleID.map || style == StyleID.japanMap) {
      return _StyleGradient(style: style, vignette: showVignette, child: child);
    }
    if (style == StyleID.typeset || style == StyleID.typesetInverted) {
      return ColoredBox(color: typesetPaper(style, album), child: child);
    }
    final a = album;
    if (a == null) return _StyleGradient(style: style, vignette: showVignette, child: child);
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [a.surface.color, a.shadow.color],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.bottomRight,
              radius: 0.95,
              colors: [a.light.color.withValues(alpha: 0.5), a.light.color.withValues(alpha: 0)],
            ),
          ),
        ),
        if (showVignette)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 0.9,
                colors: [Color(0x00000000), Color(0x80000000)],
              ),
            ),
          ),
        child,
      ],
    );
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

class _StyleGradient extends StatelessWidget {
  const _StyleGradient({required this.style, required this.vignette, required this.child});
  final StyleID style;
  final bool vignette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = style.backdropHex.map(colorOfHex).toList();
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [c[0], c[1]],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.bottomRight,
              radius: 0.95,
              colors: [c[2].withValues(alpha: 0.48), c[2].withValues(alpha: 0)],
            ),
          ),
        ),
        if (vignette)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 0.95,
                colors: [Color(0x00000000), Color(0x66000000)],
              ),
            ),
          ),
        child,
      ],
    );
  }
}
