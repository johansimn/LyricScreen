import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/origami_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Origami folds words in and folds the line into a crane', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> pumpAt(double time) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: OrigamiStage(
              args: EffectStageArgs(
                lyrics: StyleSample.lyrics,
                lineIndex: 1,
                time: time,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: const Size(412, 915),
                settings: settings,
                preview: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    await pumpAt(4.1);
    await pumpAt(5.6);
    await pumpAt(8.1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
