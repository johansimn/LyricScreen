import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/ink_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Ink renders wet, dry and hand-off frames', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Ink on paper',
        words: [
          LyricWord(text: 'Ink ', start: 0.2, end: 0.8),
          LyricWord(text: 'on ', start: 0.9, end: 1.3),
          LyricWord(text: 'paper', start: 1.4, end: 2.2),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Dries into light',
        words: [
          LyricWord(text: 'Dries ', start: 4.2, end: 4.8),
          LyricWord(text: 'into ', start: 4.9, end: 5.3),
          LyricWord(text: 'light', start: 5.4, end: 6.2),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(double time, int line) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 412,
              height: 760,
              child: InkStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
                  lineIndex: line,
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
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    await frame(0.1, 0);
    await frame(1.0, 0);
    await frame(3.8, 0);
    await frame(4.3, 1);
    await frame(5.8, 1);
    await frame(8.4, 1);
  });
}
