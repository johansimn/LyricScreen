import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/matrix_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Dot Matrix flips, settles and hands off without errors', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Board flips',
        words: [
          LyricWord(text: 'Board ', start: 0.2, end: 0.8),
          LyricWord(text: 'flips', start: 0.9, end: 1.5),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Every card turns',
        words: [
          LyricWord(text: 'Every ', start: 4.2, end: 4.7),
          LyricWord(text: 'card ', start: 4.8, end: 5.2),
          LyricWord(text: 'turns', start: 5.3, end: 6.0),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(double time, int line, {bool preview = false, bool reduceMotion = false}) async {
      settings.setReduceMotion(reduceMotion);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 412,
              height: 760,
              child: MatrixStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
                  lineIndex: line,
                  time: time,
                  colors: palette.lyrics,
                  albumBackground: palette.background,
                  canvas: const Size(412, 760),
                  settings: settings,
                  preview: preview,
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    await frame(0.0, 0);
    await frame(0.25, 0);
    await frame(0.55, 0);
    await frame(1.1, 0);
    await frame(3.7, 0);
    await frame(4.05, 1);
    await frame(5.5, 1);
    await frame(8.2, 1);
    await frame(5.5, 1, preview: true);
    await frame(5.5, 1, reduceMotion: true);
  });
}
