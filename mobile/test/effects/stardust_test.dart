import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/stardust_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Stardust renders loose dust, formed words, hand-off and blow-away', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Dust becomes light',
        words: [
          LyricWord(text: 'Dust ', start: 0.2, end: 0.8),
          LyricWord(text: 'becomes ', start: 0.9, end: 1.7),
          LyricWord(text: 'light', start: 1.8, end: 2.6),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Then spirals away',
        words: [
          LyricWord(text: 'Then ', start: 4.2, end: 4.8),
          LyricWord(text: 'spirals ', start: 4.9, end: 5.7),
          LyricWord(text: 'away', start: 5.8, end: 6.6),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(double time, int line, {bool preview = false, bool reduce = false}) async {
      settings.reduceMotion = reduce;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF04051A),
          body: Center(
            child: SizedBox(
              width: 412,
              height: 760,
              child: StardustStage(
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

    await frame(0.0, 0); // loose dust before the line
    await frame(0.8, 0); // words forming and igniting
    await frame(1.9, 0); // karaoke light crossing the line
    await frame(3.2, 0); // settled and shimmering
    await frame(4.2, 1); // previous line blowing away, next line arriving
    await frame(5.9, 1); // new line formed
    await frame(8.6, 1); // final dissolve
    await frame(1.9, 0, preview: true); // preview gallery scaling
    await frame(1.9, 0, reduce: true); // Reduce Motion path
  });
}
