import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/orbit_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Orbit renders turn, front, glow and hand-off frames', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Worlds turn to light',
        words: [
          LyricWord(text: 'Worlds ', start: 0.2, end: 0.9),
          LyricWord(text: 'turn ', start: 1.1, end: 1.6),
          LyricWord(text: 'to ', start: 1.8, end: 2.1),
          LyricWord(text: 'light', start: 2.4, end: 3.2),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Round the star',
        words: [
          LyricWord(text: 'Round ', start: 4.2, end: 4.8),
          LyricWord(text: 'the ', start: 5.0, end: 5.3),
          LyricWord(text: 'star', start: 5.6, end: 6.4),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(double time, int line, {bool reduced = false}) async {
      if (reduced) settings.setReduceMotion(true);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 412,
              height: 760,
              child: OrbitStage(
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

    await frame(0.05, 0);
    await frame(0.4, 0);
    await frame(1.0, 0);
    await frame(3.8, 0);
    await frame(4.4, 1);
    await frame(5.8, 1);
    await frame(8.2, 1, reduced: true);
  });
}
