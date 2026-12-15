import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/construction_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'construction rises, lights the letters and hands off without errors',
    (tester) async {
      final settings = AppSettings.memory()..setPreviewAnimations(false);
      addTearDown(settings.dispose);
      final palette = AlbumColors.fallback().vibrant;
      final lineIndex = 1;
      final line = StyleSample.lyrics.lines[lineIndex];
      final times = [
        line.start - 0.8,
        line.start - 0.1,
        line.words.first.start + 0.15,
        line.words.last.start + 0.9,
        line.end + 0.35,
      ];
      for (final time in times) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 412,
                height: 760,
                child: ConstructionStage(
                  args: EffectStageArgs(
                    lyrics: StyleSample.lyrics,
                    lineIndex: lineIndex,
                    time: time,
                    colors: palette.lyrics,
                    albumBackground: palette.background,
                    canvas: const Size(412, 760),
                    settings: settings,
                    preview: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'time $time');
      }
    },
  );
}
