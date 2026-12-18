import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/cereal_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  EffectStageArgs args(AppSettings settings, double t, {bool preview = false, Size canvas = const Size(412, 420)}) {
    final palette = AlbumColors.fallback().vibrant;
    return EffectStageArgs(
      lyrics: StyleSample.lyrics,
      lineIndex: StyleSample.lyrics.lineIndexAt(t) ?? 0,
      time: t,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: canvas,
      settings: settings,
      preview: preview,
    );
  }

  testWidgets('CerealStage paints the bowl, rising letters, frosting and the sink without errors',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final schedule = debugCerealSchedule(args(settings, 0)).first;

    Future<void> frame(double t, {bool preview = false, Size canvas = const Size(412, 420)}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: CerealStage(args: args(settings, t, preview: preview, canvas: canvas)))),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $t');
    }

    // Before the line, rising and frosting, sinking, and the next line.
    final sinkMid = (schedule.sinks.first + schedule.clear) / 2;
    for (final t in [
      -1.0,
      schedule.enter + 0.1,
      schedule.enter + 0.6,
      sinkMid,
      schedule.clear + 0.1,
      schedule.done + 0.3,
      9.0,
    ]) {
      await frame(t);
    }
    // A tall phone canvas and a style-picker preview.
    await frame(schedule.enter + 0.6, canvas: const Size(412, 860));
    await frame(schedule.enter + 0.6, preview: true, canvas: const Size(180, 120));

    settings.setReduceMotion(true);
    await frame(schedule.enter + 0.6);
    await frame(sinkMid);
  });

  test('letters rise before they are sung and sink before the next line rises', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final lines = debugCerealSchedule(args(settings, 0));
    expect(lines, isNotEmpty);
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      expect(l.breaches, isNotEmpty);
      expect(l.sinks.length, l.breaches.length);
      expect(l.enter, lessThan(l.breaches.reduce((a, b) => a < b ? a : b)));
      expect(l.clear, lessThan(l.done));
      // Letters sink in reading order, and all before the line clears.
      for (var k = 1; k < l.sinks.length; k++) {
        expect(l.sinks[k], greaterThanOrEqualTo(l.sinks[k - 1]));
      }
      expect(l.sinks.last, lessThan(l.clear));
      // No letter of the next line breaks the surface before this one has cleared.
      if (i + 1 < lines.length) {
        for (final b in lines[i + 1].breaches) {
          expect(b, greaterThanOrEqualTo(l.clear - 1e-9));
        }
      }
    }
  });
}
