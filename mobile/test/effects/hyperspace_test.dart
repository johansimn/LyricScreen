import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/hyperspace_style.dart';
import 'package:material_ui/material_ui.dart';

Lyrics _sample() => const Lyrics(
      lines: [
        LyricLine(
          start: 1.0,
          end: 3.0,
          text: 'Style preview',
          words: [
            LyricWord(text: 'Style ', start: 1.0, end: 1.6),
            LyricWord(text: 'preview', start: 1.7, end: 2.7),
          ],
          timing: LineTiming.source,
        ),
        LyricLine(
          start: 3.4,
          end: 5.5,
          text: 'Turns bring light',
          words: [
            LyricWord(text: 'Turns ', start: 3.4, end: 4.0),
            LyricWord(text: 'bring ', start: 4.1, end: 4.6),
            LyricWord(text: 'light', start: 4.7, end: 5.3),
          ],
          timing: LineTiming.source,
        ),
      ],
    );

void main() {
  testWidgets('HyperspaceStage renders the tunnel and word turns without errors', (tester) async {
    final settings = AppSettings.memory()..setReduceMotion(false);
    addTearDown(settings.dispose);
    final lyrics = _sample();
    final palette = AlbumColors.fallback().vibrant;
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final time in [0.35, 0.9, 1.45, 2.2, 3.35, 4.3, 5.9]) {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: SizedBox(
            width: 412,
            height: 700,
            child: HyperspaceStage(
              args: EffectStageArgs(
                lyrics: lyrics,
                lineIndex: lyrics.lineIndexAt(time) ?? 0,
                time: time,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: const Size(412, 700),
                settings: settings,
                preview: false,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $time');
    }
  });
}
