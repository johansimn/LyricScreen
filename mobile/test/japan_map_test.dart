import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/style_catalog.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/lyric_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/district_geography.dart';
import 'package:lyricscreen_mobile/ui/styles/district_gpu.dart';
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
    // 3019 footprints less the parts hidden inside others, plus the Umeda Sky Building.
    expect(v.volumeCount, inInclusiveRange(2600, 3020));
    // Every piece is a triangle or a quad.
    expect(v.counts.every((c) => c == 3 || c == 4), isTrue);
    expect(source.terrain.elevation(0, 0), inInclusiveRange(-5, 15));
  });

  test('ear clipping triangulates a concave footprint', () {
    // An L shape: 6 corners, 4 triangles.
    final ids = districtTriangulate([0, 2, 2, 1, 1, 0], [0, 0, 1, 1, 2, 2]);
    expect(ids.length, 12);
  });

  test('the GPU pass projects like the camera, with the Mac depth', () {
    final cam = DistrictCamera(0.3, geo, const Size(1440, 900), DistrictFraming(geo.position(0.3), 1.7, 0.9, 0.84));
    final m = DistrictGpu.mvp(cam);
    (double, double, double) clip(double x, double y, double z) =>
        (m[0] * x + m[4] * y + m[8] * z + m[12], m[1] * x + m[5] * y + m[9] * z + m[13], m[2] * x + m[6] * y + m[10] * z + m[14]);
    for (final q in [cam.center, cam.center + const Offset(120, -80), cam.center + const Offset(-300, 210)]) {
      final (nx, ny, _) = clip(q.dx, q.dy, 0);
      final screen = cam.apply(q);
      expect((nx + 1) / 2 * 1440, closeTo(screen.dx, 1e-2));
      expect((1 - ny) / 2 * 900, closeTo(screen.dy, 1e-2));
      // A point raised by h rises on screen by zoom * sqrt(1 - pitch^2) * h, and comes nearer.
      final (_, ry, rz) = clip(q.dx, q.dy, 40);
      expect((1 - ry) / 2 * 900, closeTo(screen.dy - cam.zoom * cam.altitudeScale * 40, 1e-2));
      expect(rz, lessThan(clip(q.dx, q.dy, 0).$3));
    }
    // The ground point nearer the viewer (larger ground depth) is nearer in the depth buffer too.
    final toward = Offset(cam.sinA, cam.cosA) * 50;
    expect(clip(cam.center.dx + toward.dx, cam.center.dy + toward.dy, 0).$3, lessThan(clip(cam.center.dx, cam.center.dy, 0).$3));
    // Depth stays inside the clip range across the survey.
    for (final corner in [const Offset(-1380, -1380), const Offset(1380, 1380), const Offset(1380, -1380)]) {
      final z = clip(corner.dx, corner.dy, 200).$3;
      expect(z, inInclusiveRange(0.0, 1.0));
    }
  });

  test('the GPU mesh holds every face whole', () {
    final v = geo.source.volumes;
    expect(v.mesh.length % 21, 0);
    // Pieces split walls and roofs; the mesh keeps them whole, so it has fewer triangles.
    var pieceTriangles = 0;
    for (var i = 0; i < v.count; i++) {
      pieceTriangles += v.counts[i] == 4 ? 2 : 1;
    }
    expect(v.mesh.length ~/ 21, inExclusiveRange(1000, pieceTriangles));
    for (var i = 3; i < v.mesh.length; i += 7) {
      expect(v.mesh[i + 3], 1.0, reason: 'faces are opaque');
    }
  });

  testWidgets('Flutter GPU draws the buildings when it is available', (tester) async {
    // Runs under `flutter test --enable-impeller --enable-flutter-gpu`; elsewhere the painter's
    // path stands in, which the frame tests above cover.
    final start = DistrictGpu.start(geo.source.volumes, () {});
    if (start == null) {
      markTestSkipped('Flutter GPU is unavailable here');
      return;
    }
    final renderer = await tester.runAsync(() => start);
    expect(renderer, isNotNull);
    final cam = DistrictCamera(0.3, geo, const Size(400, 300), null);
    final image = renderer!.render(cam, 1)!;
    expect((image.width, image.height), (400, 300));
    final pixels = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
    var covered = 0;
    for (var i = 3; i < pixels.lengthInBytes; i += 4) {
      if (pixels.getUint8(i) > 0) covered++;
    }
    // Buildings cover part of the view; the rest stays clear for the basemap.
    expect(covered / (400 * 300), inExclusiveRange(0.05, 0.95));
    // The same camera reuses its frame.
    expect(identical(renderer.render(cam, 1), image), isTrue);
  });

  test('continuous corners follow the curve SwiftUI draws', () {
    // Points SwiftUI's Path(roundedRect:cornerRadius:style: .continuous) passes through, with the
    // outward normal there: an unclamped corner, one squeezed by a short side, and one whose
    // radius shrinks to half the side.
    final cases = <(Rect, double, Offset, Offset)>[
      (const Rect.fromLTWH(0, 0, 1000, 1000), 100, const Offset(992.508860, 936.850601), const Offset(0.95, 0.31)),
      (const Rect.fromLTWH(0, 0, 100, 60), 20, const Offset(98.501772, 47.370120), const Offset(0.95, 0.31)),
      (const Rect.fromLTWH(0, 0, 100, 60), 20, const Offset(30.573299, 60), const Offset(0, 1)),
      (const Rect.fromLTWH(0, 0, 30, 30), 20, const Offset(20.527590, 28.876329), const Offset(0.31, 0.95)),
      (const Rect.fromLTWH(0, 0, 60, 18), 6, const Offset(56.211036, 17.550532), const Offset(0.31, 0.95)),
    ];
    for (final (rect, r, on, normal) in cases) {
      final path = macContinuousRect(rect, r);
      expect(path.getBounds(), rect);
      expect(path.contains(on - normal * 0.25), isTrue, reason: '$rect r=$r inside $on');
      expect(path.contains(on + normal * 0.25), isFalse, reason: '$rect r=$r outside $on');
    }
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

  test('building parts inside a taller outline are left out', () {
    // A 10 m box inside a 20 m box, and a 30 m box inside the same outline.
    String ring(double a, double b) => '[[$a,$a],[$b,$a],[$b,$b],[$a,$b]]';
    final json = '{"buildings":['
        '{"p":${ring(0, 40)},"z":20,"b":0,"k":0},'
        '{"p":${ring(5, 15)},"z":10,"b":0,"k":0},'
        '{"p":${ring(20, 30)},"z":30,"b":0,"k":0}],'
        '"roads":[],"areas":[],"places":[],"route":[[0,0],[50,0],[50,50]],'
        '"terrain":{"step":35,"extent":875,"side":2,"heights":[0,0,0,0],"measured":0}}';
    final volumes = decodeDistrict(Uint8List.fromList(json.codeUnits)).volumes;
    // The outline, the tall part and the Umeda Sky Building: the hidden 10 m part is gone.
    expect(volumes.volumeCount, 3);
    // The tall part's walls start at the outline's 20 m roof.
    final tall = volumes.ranges[2];
    var lowest = double.infinity;
    for (var i = tall; i < volumes.ranges[3]; i++) {
      for (var q = 0; q < volumes.counts[i]; q++) {
        lowest = lowest < volumes.pts[12 * i + 3 * q + 2] ? lowest : volumes.pts[12 * i + 3 * q + 2];
      }
    }
    expect(lowest, closeTo(20, 1e-6));
  });

  testWidgets('Full Screen with no lyrics plays the ambient walk', (tester) async {
    DistrictGeography.installForTest(geo);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    Widget stage(StyleID style, Lyrics lyrics, {bool fullScreen = true}) => MaterialApp(
          home: SizedBox(
            width: 800,
            height: 500,
            child: LyricStage(
                style: style, lyrics: lyrics, time: 12, colors: palette.lyrics, albumBackground: null, settings: settings, fullScreen: fullScreen),
          ),
        );
    await tester.pumpWidget(stage(StyleID.japanMap, const Lyrics(lines: [])));
    expect(find.byType(MacStyleStage<JapanMapPrepared>), findsOneWidget);
    await tester.pumpWidget(stage(StyleID.japanMap, const Lyrics(lines: [], source: 'Instrumental')));
    expect(find.byType(MacStyleStage<JapanMapPrepared>), findsOneWidget);
    expect(find.text('Instrumental track'), findsOneWidget);
    // The window keeps its message, as on the Mac, and so does every other style.
    await tester.pumpWidget(stage(StyleID.japanMap, const Lyrics(lines: []), fullScreen: false));
    expect(find.byType(MacStyleStage<JapanMapPrepared>), findsNothing);
    await tester.pumpWidget(stage(StyleID.map, const Lyrics(lines: [])));
    expect(find.byType(MacStyleStage<JapanMapPrepared>), findsNothing);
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
