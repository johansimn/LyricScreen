import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/style_catalog.dart';

void main() {
  group('Style catalog', () {
    test('existing style and pin names migrate to Cereal', () {
      expect(StyleID.fromName('kintsugi'), StyleID.cereal);
      expect(StyleID.fromName('cereal'), StyleID.cereal);
      expect(StyleID.fromName('unknown'), StyleID.visual);
    });

    test('has all 40 styles in the same order as macOS', () {
      expect(StyleID.values, hasLength(40));
      expect(StyleID.values.map((s) => s.title).toList(), [
        'Ship', 'Fisheye', 'Visual', 'Fisheye Visual',
        'Codestyle', 'Codestyle Visual', 'Branches', 'Web', 'Constellation', 'Typeset', 'Typeset Inverted',
        'Messages', 'Money', 'Map', 'Japan 3D', 'Notifications',
        'Aurora', 'Ink', 'Neon', 'Departures', 'Vinyl', 'Stardust', 'Prism', 'Rain', 'Orbit', 'Scope',
        'Liquid Glass', 'Halo', 'Spatial',
        'Construction', 'Cables', 'Hyperspace', 'Flame', 'Origami', 'Mosaic', 'DJ Booth', 'Darts', 'Slime', 'Cereal',
        'Fireworks',
      ]);
      expect(StyleID.values.map((s) => s.name).toSet(), hasLength(40));
    });

    test('removed style falls back to Visual and its pin is dropped', () {
      expect(StyleID.fromName('stainedGlass'), StyleID.visual);
      final dir = Directory.systemTemp.createTempSync('lyricscreen_style_migration_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/settings.json';
      File(path).writeAsStringSync(jsonEncode({
        'style': 'stainedGlass',
        'pinned': ['messages', 'stainedGlass', 'mosaic'],
      }));
      final settings = AppSettings(settingsPath: path);
      addTearDown(settings.dispose);
      expect(settings.style, StyleID.visual);
      expect(settings.pinned, [StyleID.messages, StyleID.mosaic]);
    });

    test('family counts match the five families', () {
      int count(StyleFamily f) => StyleID.values.where((s) => s.family == f).length;
      expect(count(StyleFamily.kineticType), 4);
      expect(count(StyleFamily.motionScenes), 7);
      expect(count(StyleFamily.phoneScreens), 5);
      expect(count(StyleFamily.visualizers), 13);
      expect(count(StyleFamily.showpieces), 11);
    });

    test('every style has a blurb and three valid backdrop colors', () {
      for (final style in StyleID.values) {
        expect(style.blurb.trim(), isNotEmpty, reason: style.name);
        expect(style.backdropHex, hasLength(3), reason: style.name);
        for (final hex in style.backdropHex) {
          expect(RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex), isTrue, reason: hex);
        }
      }
    });

    test('map styles are flagged and keep navigation palettes', () {
      expect(StyleID.values.where((s) => s.isMap).toList(), [StyleID.map, StyleID.japanMap]);
      expect(StyleID.japanMap.drawsWithoutLyrics, isTrue);
      expect(StyleID.map.drawsWithoutLyrics, isFalse);
    });

    test('font choices and parsing behave', () {
      expect(LyricFontChoice.values, hasLength(7));
      expect(StyleID.fromName('liquidGlass'), StyleID.liquidGlass);
      expect(StyleID.fromName('missing'), StyleID.visual);
      expect(LyricFontChoice.fromName('didot'), LyricFontChoice.didot);
      expect(LyricFontChoice.fromName('missing'), LyricFontChoice.sfPro);
      expect(colorFromHex('#F2B54A'), 0xFFF2B54A);
    });

    test('Kintsugi is gone: its saved name opens Cereal, as on the Mac', () {
      expect(StyleID.values.map((s) => s.name), isNot(contains('kintsugi')));
      expect(StyleID.fromName('kintsugi'), StyleID.cereal);
      expect(StyleID.fromName('cereal'), StyleID.cereal);

      final dir = Directory.systemTemp.createTempSync('lyricscreen_kintsugi_test_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final path = '${dir.path}/settings.json';
      File(path).writeAsStringSync(jsonEncode({
        'style': 'kintsugi',
        'pinned': ['visual', 'kintsugi'],
      }));
      final settings = AppSettings(settingsPath: path);
      addTearDown(settings.dispose);
      expect(settings.style, StyleID.cereal);
      expect(settings.pinned, [StyleID.visual, StyleID.cereal]);
    });
  });
}
