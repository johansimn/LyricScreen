import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/matrix_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Departures flips, settles and hands off without errors', (tester) async {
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

    Future<void> frame(
      double time,
      int line, {
      bool preview = false,
      bool reduceMotion = false,
      Size size = const Size(412, 760),
      LyricColors? colors,
      AlbumBackground? background,
    }) async {
      settings.setReduceMotion(reduceMotion);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: MatrixStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
                  lineIndex: line,
                  time: time,
                  colors: colors ?? palette.lyrics,
                  albumBackground: background ?? palette.background,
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

    // Responsive NRT departures board: compact, wide and card layouts plus rotating clock.
    const warm = LyricColors(
      text: RGBA(0.98, 0.96, 1.0),
      highlight: RGBA(0.95, 0.34, 0.22),
      secondary: RGBA(0.28, 0.55, 0.95, 0.7),
    );
    const warmBg = AlbumBackground(
      shadow: RGBA(0.05, 0.03, 0.03),
      surface: RGBA(0.30, 0.18, 0.13),
      light: RGBA(0.55, 0.30, 0.22),
    );
    await frame(5.5, 1, size: const Size(1600, 900));
    await frame(12.0, 1, size: const Size(2600, 1400), colors: warm, background: warmBg);
    await frame(305.0, 1, size: const Size(1600, 900));
    await frame(1820.0, 1, size: const Size(190, 260), preview: true);
  });
}
