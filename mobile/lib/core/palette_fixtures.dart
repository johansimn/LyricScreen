import 'dart:typed_data';

/// A small synthetic cover used for palette regression tests and the built-in demo tracks.
class CoverShape {
  const CoverShape(this.x, this.y, this.w, this.h, this.hex);
  final double x, y, w, h;
  final String hex;
}

class PaletteFixture {
  const PaletteFixture(this.name, this.base, this.shapes);
  final String name;
  final String base;
  final List<CoverShape> shapes;

  int get width => 64;
  int get height => 64;

  /// Straight-alpha sRGB RGBA bytes for the cover.
  Uint8List rgbaBytes({int size = 64}) {
    final out = Uint8List(size * size * 4);
    int rgb(String hex) {
      final s = hex.replaceFirst('#', '');
      return int.parse('FF$s', radix: 16);
    }

    final baseValue = rgb(base);
    final rects = shapes
        .map((s) => (
              x0: s.x * size,
              y0: s.y * size,
              x1: (s.x + s.w) * size,
              y1: (s.y + s.h) * size,
              value: rgb(s.hex),
            ))
        .toList();
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        var value = baseValue;
        final px = x + 0.5;
        final py = y + 0.5;
        for (final r in rects) {
          if (px >= r.x0 && px < r.x1 && py >= r.y0 && py < r.y1) value = r.value;
        }
        final off = (y * size + x) * 4;
        out[off] = (value >> 16) & 0xFF;
        out[off + 1] = (value >> 8) & 0xFF;
        out[off + 2] = value & 0xFF;
        out[off + 3] = 255;
      }
    }
    return out;
  }
}

/// Same synthetic covers as LyricScreen's Swift `tools/palettetest` fixtures.
const List<PaletteFixture> paletteFixtures = [
  PaletteFixture('darkNavy', '#0B1D30', [
    CoverShape(0.18, 0.25, 0.64, 0.50, '#1D354F'),
    CoverShape(0.05, 0.05, 0.20, 0.20, '#112438'),
    CoverShape(0.72, 0.68, 0.18, 0.14, '#7A5B45'),
    CoverShape(0.35, 0.55, 0.12, 0.10, '#E6E1DA'),
  ]),
  PaletteFixture('darkOlive', '#1A190C', [
    CoverShape(0.15, 0.15, 0.70, 0.70, '#3B371B'),
    CoverShape(0.10, 0.55, 0.25, 0.25, '#768768'),
    CoverShape(0.60, 0.20, 0.25, 0.25, '#6F3814'),
    CoverShape(0.35, 0.40, 0.18, 0.18, '#99B4A0'),
  ]),
  PaletteFixture('whitePortrait', '#F2F0EB', [
    CoverShape(0.25, 0.15, 0.50, 0.70, '#C7B8A6'),
    CoverShape(0.35, 0.35, 0.15, 0.12, '#3F5261'),
    CoverShape(0.52, 0.35, 0.15, 0.12, '#3F5261'),
    CoverShape(0.44, 0.44, 0.10, 0.10, '#243544'),
    CoverShape(0.32, 0.68, 0.36, 0.10, '#5A6E7E'),
  ]),
  PaletteFixture('whitePurple', '#F7F5F0', [
    CoverShape(0.12, 0.15, 0.28, 0.70, '#8E3C81'),
    CoverShape(0.55, 0.20, 0.30, 0.30, '#E0A23C'),
    CoverShape(0.55, 0.65, 0.30, 0.12, '#2A2020'),
    CoverShape(0.45, 0.45, 0.06, 0.10, '#8E3C81'),
  ]),
  PaletteFixture('whiteMono', '#F7F7F4', [
    CoverShape(0.25, 0.48, 0.50, 0.04, '#2A2A2C'),
    CoverShape(0.42, 0.30, 0.16, 0.40, '#EAEAE6'),
  ]),
  PaletteFixture('darkRed', '#1B0A0F', [
    CoverShape(0.12, 0.15, 0.76, 0.70, '#2A0F17'),
    CoverShape(0.28, 0.20, 0.15, 0.10, '#E80012'),
    CoverShape(0.55, 0.22, 0.20, 0.20, '#7C545E'),
    CoverShape(0.35, 0.55, 0.30, 0.25, '#D9D2CE'),
  ]),
  PaletteFixture('brightAqua', '#18B7C9', [
    CoverShape(0.20, 0.20, 0.60, 0.60, '#F2D36B'),
    CoverShape(0.35, 0.35, 0.30, 0.30, '#E6559A'),
  ]),
];

PaletteFixture? demoFixtureByName(String name) {
  for (final f in paletteFixtures) {
    if (f.name == name) return f;
  }
  return null;
}
