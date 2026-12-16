import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/darts_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('DartsStage paints flight, impact, markers and reduce motion without errors', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 620);

    // Times cover pre-flight, impact, stuck lyric, and handover to the next dart.
    for (final t in [3.6, 4.35, 4.95, 5.6, 6.2, 8.1, 8.4, 11.4]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: DartsStage(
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
          child: SizedBox(
            width: 180,
            height: 225,
            child: DartsStage(
              args: EffectStageArgs(
                lyrics: StyleSample.lyrics,
                lineIndex: 1,
                time: 4.95,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: const Size(180, 225),
                settings: settings,
                preview: true,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'preview tile');

    settings.setReduceMotion(true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DartsStage(
          args: EffectStageArgs(
            lyrics: StyleSample.lyrics,
            lineIndex: 1,
            time: 4.95,
            colors: palette.lyrics,
            albumBackground: palette.background,
            canvas: canvas,
            settings: settings,
            preview: false,
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'reduce motion');
  });
}
