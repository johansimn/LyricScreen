import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/stained_glass_style.dart';
import 'package:material_ui/material_ui.dart';

const _lyrics = Lyrics(
  lines: [
    LyricLine(
      start: 0.5,
      end: 3.2,
      text: 'Glass light falls on the words',
      timing: LineTiming.source,
      words: [
        LyricWord(text: 'Glass ', start: 0.5, end: 0.95),
        LyricWord(text: 'light ', start: 1.0, end: 1.4),
        LyricWord(text: 'falls ', start: 1.45, end: 1.9),
        LyricWord(text: 'on ', start: 1.95, end: 2.25),
        LyricWord(text: 'the ', start: 2.3, end: 2.55),
        LyricWord(text: 'words', start: 2.6, end: 3.0),
      ],
    ),
    LyricLine(
      start: 3.2,
      end: 5.8,
      text: 'Every pane ignites',
      timing: LineTiming.source,
      words: [
        LyricWord(text: 'Every ', start: 3.2, end: 3.7),
        LyricWord(text: 'pane ', start: 3.75, end: 4.2),
        LyricWord(text: 'ignites', start: 4.25, end: 4.9),
      ],
    ),
  ],
  source: 'test',
);

void main() {
  testWidgets('StainedGlassStage lights the rose window and words without errors', (tester) async {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(double t, {bool preview = false, Size size = const Size(412, 420)}) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF07060D),
            body: Center(
              child: StainedGlassStage(
                args: EffectStageArgs(
                  lyrics: _lyrics,
                  lineIndex: t >= 3.2 ? 1 : 0,
                  time: t,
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
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $t preview $preview');
    }

    await frame(0.1); // before the first line: dim rose window
    await frame(0.55); // line arrival and first word pop
    await frame(1.05); // second word ignites panes
    await frame(2.7); // active word with bevel and sparks
    await frame(3.3); // hand-off and radial wave
    await frame(4.6); // final line
    await frame(6.9); // after everything has left
    await frame(2.7, preview: true, size: const Size(320, 320));

    // Wide desktop-sized canvas exercises the 4K-style shard rings and lead path.
    await frame(2.7, size: const Size(1920, 1080));

    settings.setReduceMotion(true);
    await frame(1.05);
    settings.setReduceMotion(false);

    final custom = AlbumColors.fallback().trueMatch;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StainedGlassStage(
              args: EffectStageArgs(
                lyrics: _lyrics,
                lineIndex: 0,
                time: 1.2,
                colors: custom.lyrics,
                albumBackground: null,
                canvas: const Size(380, 560),
                settings: settings,
                preview: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('Stained Glass assembles each line from shards and holds it before it breaks', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    final lines = debugStainedGlassSchedule(EffectStageArgs(
      lyrics: _lyrics,
      lineIndex: 0,
      time: 0,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: const Size(380, 560),
      settings: settings,
      preview: false,
    ));
    expect(lines, isNotEmpty);
    for (final l in lines) {
      expect(l.shards, greaterThan(0));
      expect(l.assembled, greaterThan(l.enter));
      expect(l.exit, greaterThanOrEqualTo(l.enter + 1.3 - 1e-9));
      expect(l.gone, greaterThan(l.exit));
    }
  });
}
