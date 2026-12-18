import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/slime_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Slime lands before it melts and keeps the same timings after seeks', (tester) async {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    EffectStageArgs at(double time) => EffectStageArgs(
      lyrics: StyleSample.lyrics,
      lineIndex: StyleSample.lyrics.lineIndexAt(time) ?? 0,
      time: time,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: const Size(412, 690),
      settings: settings,
      preview: false,
    );
    final schedule = debugSlimeSchedule(at(5.2));
    expect(schedule, isNotEmpty);
    for (final line in schedule) {
      expect(line.begin, lessThan(line.firstLand));
      expect(line.firstLand, lessThan(line.meltStart));
      expect(line.meltStart, lessThan(line.gone));
    }
    expect(debugSlimeSchedule(at(19)), schedule);
    expect(debugSlimeSchedule(at(1)), schedule);
  });

  testWidgets('SlimeStage paints pop, drip and reduce-motion frames without errors',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 420);

    for (final t in [4.2, 4.4, 4.7, 4.95, 6.2, 9.0]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SlimeStage(
              args: EffectStageArgs(
                lyrics: StyleSample.lyrics,
                lineIndex: StyleSample.lyrics.lineIndexAt(t) ?? 0,
                time: t,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: canvas,
                settings: settings,
                preview: false,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $t');
    }

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SlimeStage(
            args: EffectStageArgs(
              lyrics: StyleSample.lyrics,
              lineIndex: StyleSample.lyrics.lineIndexAt(4.95) ?? 0,
              time: 4.95,
              colors: palette.lyrics,
              albumBackground: palette.background,
              canvas: canvas,
              settings: settings,
              preview: true,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'preview');

    settings.setReduceMotion(true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SlimeStage(
            args: EffectStageArgs(
              lyrics: StyleSample.lyrics,
              lineIndex: StyleSample.lyrics.lineIndexAt(4.95) ?? 0,
              time: 4.95,
              colors: palette.lyrics,
              albumBackground: palette.background,
              canvas: canvas,
              settings: settings,
              preview: false,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'reduce motion');
  });

  test('Slime words land before they are sung and each line melts after it lands', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    final lines = debugSlimeSchedule(EffectStageArgs(
      lyrics: StyleSample.lyrics,
      lineIndex: 0,
      time: 0,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: const Size(412, 420),
      settings: settings,
      preview: false,
    ));
    expect(lines, isNotEmpty);
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      expect(l.begin, lessThan(l.firstLand));
      expect(l.meltStart, greaterThanOrEqualTo(l.firstLand + 0.6 - 1e-9));
      expect(l.gone, greaterThan(l.meltStart));
      if (i > 0) expect(l.begin, greaterThanOrEqualTo(lines[i - 1].begin));
    }
  });
}
