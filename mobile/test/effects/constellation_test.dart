import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/constellation_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Constellation renders star words, pop ignition, real constellation cycles and exit frames', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Written in stars',
        words: [
          LyricWord(text: 'Written ', start: 0.2, end: 0.8),
          LyricWord(text: 'in ', start: 0.9, end: 1.3),
          LyricWord(text: 'stars', start: 1.4, end: 2.2),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Connect the sky',
        words: [
          LyricWord(text: 'Connect ', start: 4.2, end: 4.8),
          LyricWord(text: 'the ', start: 4.9, end: 5.3),
          LyricWord(text: 'sky', start: 5.4, end: 6.2),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(double time, int line, {bool reduced = false}) async {
      settings.setReduceMotion(reduced);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 412,
              height: 760,
              child: ConstellationStage(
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

    // Intro rest, pre-word drift, ignition flare, committed line, hand-off and exit.
    await frame(-0.3, 0);
    await frame(0.25, 0);
    await frame(0.7, 0);
    await frame(1.5, 0);
    await frame(3.8, 0);
    await frame(4.4, 1);
    await frame(6.8, 1);
    await frame(8.5, 1);
    // Later times cycle through the shared real-constellation catalog and crossfades.
    await frame(9.4, 0);
    await frame(17.8, 1);
    await frame(26.2, 0);
    await frame(1.5, 0, reduced: true);
  });
}
