import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/cereal_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('CerealStage floats words out of the milk without errors', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 420);

    for (final t in [4.2, 4.7, 5.2, 6.2, 7.95, 8.15, 8.3, 9.0, 5.2]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: CerealStage(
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

    settings.setReduceMotion(true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: CerealStage(
            args: EffectStageArgs(
              lyrics: StyleSample.lyrics,
              lineIndex: StyleSample.lyrics.lineIndexAt(5.2) ?? 0,
              time: 5.2,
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
    expect(tester.takeException(), isNull);
  });
}
