import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/district_geography.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/japan_map_style.dart';
import 'package:lyricscreen_mobile/ui/styles/mac_kit.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final source = decodeDistrict(File('assets/district/District-osaka.json').readAsBytesSync());
  final geo = DistrictGeography.from(source);

  test('the Osaka survey decodes into a walk, a basemap and volumes', () {
    expect(geo.route.length, greaterThan(300));
    expect(geo.length, greaterThan(1000));
    // The loop starts and ends where the Mac's does: the reversed survey route.
    expect(geo.position(0), geo.route.first);
    expect(geo.position(1.0), geo.position(0));
    expect(source.roads.expand((r) => r), isNotEmpty);
    expect(source.areas[0], isNotEmpty);
    expect(source.areas[1], isNotEmpty);
    final v = source.volumes;
    expect(v.volumeCount, greaterThan(3000));
    // Every piece is a triangle or a quad.
    expect(v.counts.every((c) => c == 3 || c == 4), isTrue);
    expect(source.terrain.elevation(0, 0), inInclusiveRange(-5, 15));
  });

  test('ear clipping triangulates a concave footprint', () {
    // An L shape: 6 corners, 4 triangles.
    final ids = districtTriangulate([0, 2, 2, 1, 1, 0], [0, 0, 1, 1, 2, 2]);
    expect(ids.length, 12);
  });

  test('the camera inverts its own projection', () {
    final cam = DistrictCamera(0.2, geo, const Size(1440, 900), const DistrictFraming(Offset(40, -20), 1.7, 0.9, 0.82));
    const q = Offset(123, -45);
    final back = cam.invert(cam.apply(q));
    expect((back - q).distance, lessThan(1e-6));
    expect(cam.visible.contains(cam.invert(const Offset(720, 450))), isTrue);
  });

  test('frames paint through the walk, with and without lyrics', () {
    DistrictGeography.installForTest(geo);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const style = JapanMapStyle();
    for (final full in [true, false]) {
      for (final size in const [Size(1440, 900), Size(390, 844)]) {
        final args = EffectStageArgs(
            lyrics: StyleSample.lyrics, lineIndex: 0, time: 0, colors: palette.lyrics, albumBackground: null, canvas: size, settings: settings,
            preview: false, fullScreen: full);
        final env = MacEnv.of(args);
        final p = style.prepare(MacTimeline.of(StyleSample.lyrics, StyleSample.length), env);
        final empty = style.prepare(MacTimeline(const [], 150), env);
        for (final t in const [-3.0, 0.0, 4.6, 9.5, 20.0, 31.0, 1e5]) {
          for (final prepared in [p, empty]) {
            final rec = ui.PictureRecorder();
            style.paint(Canvas(rec), size, prepared, t, env);
            rec.endRecording().dispose();
          }
        }
        expect(geo.relief.lastPieces, greaterThan(0));
      }
    }
  });

  testWidgets('the bundled survey loads off the UI thread', (tester) async {
    DistrictGeography.resetForTest();
    await tester.runAsync(() async {
      expect(DistrictGeography.osaka, isNull); // starts the load
      for (var i = 0; i < 100 && DistrictGeography.osaka == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    expect(DistrictGeography.osaka?.route.length, geo.route.length);
  });
}
