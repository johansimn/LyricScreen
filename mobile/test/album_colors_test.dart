import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/oklab.dart';
import 'package:lyricscreen_mobile/core/palette_fixtures.dart';

double luminance(RGBA c) =>
    0.2126 * srgbToLinear(c.r) + 0.7152 * srgbToLinear(c.g) + 0.0722 * srgbToLinear(c.b);

double contrastOver(RGBA fg, RGBA bg) {
  final a = fg.a.clamp(0.0, 1.0);
  final c = RGBA(
    fg.r * a + bg.r * (1 - a),
    fg.g * a + bg.g * (1 - a),
    fg.b * a + bg.b * (1 - a),
  );
  final l1 = luminance(c), l2 = luminance(bg);
  return (l1 > l2 ? l1 + 0.05 : l2 + 0.05) / (l1 > l2 ? l2 + 0.05 : l1 + 0.05);
}

double hueOf(RGBA c) => OKLab.fromSrgbRgba(c).hue;

/// Reference hues from LyricScreen's Swift `AlbumColors` on the exact same RGBA fixture bytes
/// (which in turn match BeatBorder's shaped palette hues for those pixels).
const Map<String, Map<ColorMatch, (double, double)>> expectedHues = {
  'darkNavy': {
    ColorMatch.trueMatch: (-1.89572, 0.98588),
    ColorMatch.vibrant: (-1.89572, 0.98588),
  },
  'darkOlive': {
    ColorMatch.trueMatch: (1.76645, 1.76645),
    ColorMatch.vibrant: (1.76645, 2.29094),
  },
  'whitePortrait': {
    ColorMatch.trueMatch: (-2.03329, -2.03329),
    ColorMatch.vibrant: (-2.33251, -2.33329),
  },
  'whitePurple': {
    ColorMatch.trueMatch: (-0.45332, -0.45332),
    ColorMatch.vibrant: (-0.45329, 1.32571),
  },
  'whiteMono': {
    ColorMatch.trueMatch: (-2.03329, -2.03329),
    ColorMatch.vibrant: (-2.33251, -1.73327),
  },
  'darkRed': {
    ColorMatch.trueMatch: (0.05391, 0.31642),
    ColorMatch.vibrant: (0.05391, 0.31642),
  },
  'brightAqua': {
    ColorMatch.trueMatch: (-2.66053, -0.10274),
    ColorMatch.vibrant: (-2.66061, -0.10274),
  },
};

void main() {
  group('AlbumColors palette parity', () {
    for (final fixture in paletteFixtures) {
      test('${fixture.name}: contrast floors and BeatBorder hues in both modes', () {
        final palettes = AlbumColors.palettesFromRgba(fixture.rgbaBytes(), fixture.width, fixture.height);
        for (final match in ColorMatch.values) {
          final palette = palettes[match];
          final lyrics = palette.lyrics;
          final surface = palette.background.surface;
          final expected = expectedHues[fixture.name]![match]!;
          expect(contrastOver(lyrics.highlight, surface), greaterThanOrEqualTo(4.49),
              reason: '${fixture.name}/${match.name} highlight contrast');
          expect(contrastOver(lyrics.secondary, surface), greaterThanOrEqualTo(4.49),
              reason: '${fixture.name}/${match.name} secondary contrast');
          expect(contrastOver(lyrics.text, surface), greaterThanOrEqualTo(7),
              reason: '${fixture.name}/${match.name} text contrast');
          expect(lyrics.secondary.a, closeTo(0.62, 0.001));
          expect(lyrics.highlight.a, 1);
          // Tight tolerance: the Dart port and Swift reference use the same fixture pixels.
          expect(hueGap(hueOf(lyrics.highlight), expected.$1), lessThan(0.015),
              reason: '${fixture.name}/${match.name} highlight hue');
          expect(hueGap(hueOf(lyrics.secondary), expected.$2), lessThan(0.015),
              reason: '${fixture.name}/${match.name} secondary hue');
        }
      });
    }

    test('dark covers get a visible, hue-preserving highlight and secondary', () {
      final fixture = paletteFixtures.firstWhere((f) => f.name == 'darkNavy');
      final palettes = AlbumColors.palettesFromRgba(fixture.rgbaBytes(), fixture.width, fixture.height);
      for (final match in ColorMatch.values) {
        final palette = palettes[match];
        final surface = palette.background.surface;
        expect(contrastOver(palette.lyrics.highlight, surface), greaterThanOrEqualTo(4.5));
        expect(contrastOver(palette.lyrics.secondary, surface), greaterThanOrEqualTo(4.5));
        // Hue stays in the blue family (blue channel dominant), not washed to neutral.
        expect(palette.lyrics.highlight.b, greaterThan(palette.lyrics.highlight.r * 1.15));
        expect(palette.lyrics.highlight.b, greaterThan(palette.lyrics.highlight.g));
      }
    });

    test('matches BeatBorder accent-hue behavior on mostly white covers', () {
      final fixture = paletteFixtures.firstWhere((f) => f.name == 'whitePurple');
      final palettes = AlbumColors.palettesFromRgba(fixture.rgbaBytes(), fixture.width, fixture.height);
      for (final match in ColorMatch.values) {
        final hl = palettes[match].lyrics.highlight;
        // The primary accent hue is purple, far from the neutral slate hue (~-2.03 rad).
        expect(hueGap(hueOf(hl), -0.45332), lessThan(0.03));
        expect(hueGap(hueOf(hl), -2.03319), greaterThan(0.5));
      }
    });

    test('empty input falls back safely', () {
      final palettes = AlbumColors.palettesFromRgba(Uint8List(0), 0, 0);
      expect(palettes.trueMatch.lyrics.highlight.hex, palettes.vibrant.lyrics.highlight.hex);
      expect(palettes.vibrant.lyrics.text.a, 1);
    });
  });
}
