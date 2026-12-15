import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/web_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Web spins strands, captures, dew, ripple and line hand-off', (tester) async {
    final settings = AppSettings.memory()..setPreviewAnimations(false);
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    final lyrics = StyleSample.lyrics;
    const lineIndex = 1;
    final line = lyrics.lines[lineIndex];
    final times = [
      line.start - 0.55,
      line.words.first.start - 0.1,
      line.words.first.start + 0.28,
      line.words[2].start + 0.15,
      line.words.last.start + 0.9,
      line.end - 0.2,
      line.end + 0.3,
    ];
    for (final time in times) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 412,
              height: 760,
              child: WebStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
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

    // Reduced motion and preview sizes must also render cleanly.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 180,
              height: 110,
              child: WebStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
                  lineIndex: 2,
                  time: 8.8,
                  colors: palette.lyrics,
                  albumBackground: palette.background,
                  canvas: const Size(180, 110),
                  settings: settings..setReduceMotion(true),
                  preview: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
