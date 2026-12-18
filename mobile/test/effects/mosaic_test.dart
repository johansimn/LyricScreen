import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/mosaic_style.dart';
import 'package:material_ui/material_ui.dart';

const _lyrics = Lyrics(
  lines: [
    LyricLine(
      start: 0.5,
      end: 3.2,
      text: 'Glass tiles form the light',
      timing: LineTiming.source,
      words: [
        LyricWord(text: 'Glass ', start: 0.5, end: 0.95),
        LyricWord(text: 'tiles ', start: 1.0, end: 1.4),
        LyricWord(text: 'form ', start: 1.45, end: 1.9),
        LyricWord(text: 'the ', start: 1.95, end: 2.25),
        LyricWord(text: 'light', start: 2.3, end: 2.8),
      ],
    ),
    LyricLine(
      start: 3.2,
      end: 5.8,
      text: 'Mosaic words',
      timing: LineTiming.source,
      words: [
        LyricWord(text: 'Mosaic ', start: 3.2, end: 3.8),
        LyricWord(text: 'words', start: 3.9, end: 4.4),
      ],
    ),
  ],
  source: 'test',
);

void main() {
  testWidgets('MosaicStage assembles, ripples and dissolves without errors', (tester) async {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final colors = AlbumColors.fallback().vibrant.lyrics;

    Future<void> frame(double time) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF08070D),
            body: Center(
              child: SizedBox(
                width: 380,
                height: 560,
                child: MosaicStage(
                  args: EffectStageArgs(
                    lyrics: _lyrics,
                    lineIndex: time >= 3.2 ? 1 : 0,
                    time: time,
                    colors: colors,
                    albumBackground: null,
                    canvas: const Size(380, 560),
                    settings: settings,
                    preview: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $time');
    }

    await frame(0.35); // ghost grid and first arrivals
    await frame(1.05); // word landing and ripple
    await frame(2.7); // active sung word
    await frame(3.45); // hand-off and tile wave
    await frame(5.6); // final dissolve
    await frame(6.8); // after everything has left
  });

  test('Mosaic tiles open into the line, stay placed while it is sung, and fold away after', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final colors = AlbumColors.fallback().vibrant.lyrics;
    EffectStageArgs args() => EffectStageArgs(
          lyrics: _lyrics,
          lineIndex: 0,
          time: 0,
          colors: colors,
          albumBackground: null,
          canvas: const Size(1280, 720),
          settings: settings,
          preview: false,
        );
    final early = debugMosaicFrame(args(), -0.1);
    final sung = debugMosaicFrame(args(), 2.0);
    final after = debugMosaicFrame(args(), 9.0);
    expect(sung.lines, 1);
    expect(sung.tiles, greaterThan(40));
    expect(sung.placed, greaterThan(0.99));
    expect(early.placed, lessThan(sung.placed));
    expect(after.lines, 0);
    settings.setReduceMotion(true);
    expect(debugMosaicFrame(args(), 0.2).placed, 1.0);
  });
}
