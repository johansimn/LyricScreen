import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/aurora_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Aurora renders entry, sung, hand-off, reduced-motion and preview frames', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Northern lights above',
        words: [
          LyricWord(text: 'Northern ', start: 0.2, end: 1.0),
          LyricWord(text: 'lights ', start: 1.1, end: 1.7),
          LyricWord(text: 'above', start: 1.8, end: 2.6),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Colours move with the sound',
        words: [
          LyricWord(text: 'Colours ', start: 4.2, end: 4.9),
          LyricWord(text: 'move ', start: 5.0, end: 5.5),
          LyricWord(text: 'with ', start: 5.6, end: 6.0),
          LyricWord(text: 'the ', start: 6.1, end: 6.4),
          LyricWord(text: 'sound', start: 6.5, end: 7.2),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(
      double time,
      int line, {
      Size size = const Size(412, 760),
      bool preview = false,
      bool reduceMotion = false,
    }) async {
      settings.setReduceMotion(reduceMotion);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: AuroraStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
                  lineIndex: line,
                  time: time,
                  colors: palette.lyrics,
                  albumBackground: palette.background,
                  canvas: size,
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

    await frame(-0.2, 0);
    await frame(0.35, 0);
    await frame(1.5, 0);
    await frame(3.9, 0);
    await frame(4.4, 1);
    await frame(6.8, 1);
    await frame(8.2, 1);
    await frame(2.0, 0, reduceMotion: true);
    await frame(2.0, 0, size: const Size(190, 260), preview: true);
  });
}
