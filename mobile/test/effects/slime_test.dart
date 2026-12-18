import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/slime_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Slime forms each line before it is sung and keeps the same timings after seeks', (tester) async {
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
      expect(line.enter, lessThan(line.ready));
      expect(line.ready, lessThan(line.release));
      expect(line.release, lessThan(line.gone));
    }
    expect(debugSlimeSchedule(at(19)), schedule);
    expect(debugSlimeSchedule(at(1)), schedule);
  });

  testWidgets('SlimeStage paints the pool, forming words, release and reduce-motion frames without errors',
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

  test('Slime lines form before their first word and leave before the next line is ready', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    final lines = debugSlimeSchedule(EffectStageArgs(
      lyrics: StyleSample.lyrics,
      lineIndex: 0,
      time: 0,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: const Size(1280, 720),
      settings: settings,
      preview: false,
    ));
    expect(lines, isNotEmpty);
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      // Swift MaterialLyrics: the fold opens at least 0.14 s before the first word.
      expect(l.enter, lessThanOrEqualTo(l.ready - 0.14 + 1e-9));
      expect(l.release, greaterThan(l.ready));
      expect(l.gone, greaterThan(l.release));
      if (i > 0) {
        expect(l.enter, greaterThanOrEqualTo(lines[i - 1].enter));
        // A line starts to open no earlier than 0.16 s before the last one is gone.
        expect(l.enter, greaterThanOrEqualTo(lines[i - 1].gone - 0.16 - 1e-9));
      }
    }
  });

  testWidgets('Slime builds each word\'s distance field and shades it', (tester) async {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(640, 360);
    EffectStageArgs at(double t) => EffectStageArgs(
          lyrics: StyleSample.lyrics,
          lineIndex: StyleSample.lyrics.lineIndexAt(t) ?? 0,
          time: t,
          colors: palette.lyrics,
          albumBackground: null,
          canvas: canvas,
          settings: settings,
          preview: false,
        );
    await tester.pumpWidget(MaterialApp(home: SlimeStage(args: at(5.2))));
    final word = StyleSample.lyrics.lines[StyleSample.lyrics.lineIndexAt(5.2) ?? 0].words.first.display;
    for (var i = 0; i < 40 && !debugSlimeFieldReady(at(5.2), word); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(debugSlimeFieldReady(at(5.2), word), isTrue);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
