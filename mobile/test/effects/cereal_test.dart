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

  testWidgets('CerealStage paints the bowl, breaching letters, frosting and the spoon without errors',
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

    // Before the line, breaching and frosting, the spoon's sweep, the lift and the next line.
    for (final t in [
      -1.0,
      schedule.enter + 0.1,
      schedule.enter + 0.6,
      (schedule.sweepStart + schedule.sweepEnd) / 2,
      schedule.sweepEnd + 0.2,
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
    await frame((schedule.sweepStart + schedule.sweepEnd) / 2);
  });

  test('the spoon scoops every letter during its sweep, after the line is sung', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final lines = debugCerealSchedule(args(settings, 0));
    expect(lines, isNotEmpty);
    for (final l in lines) {
      expect(l.enter, lessThan(l.sweepStart));
      expect(l.sweepStart, lessThan(l.sweepEnd));
      expect(l.sweepEnd, lessThanOrEqualTo(l.done));
      expect(l.captures, isNotEmpty);
      for (final c in l.captures) {
        expect(c, greaterThanOrEqualTo(l.sweepStart - 1e-9));
        expect(c, lessThanOrEqualTo(l.sweepEnd + 0.12 + 1e-9));
      }
    }
  });
}
