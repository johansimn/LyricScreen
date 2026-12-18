import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/constellation_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Constellation renders words on stars: approach, ignition, links, labels and exit frames', (tester) async {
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

    // Intro rest, faint approaching stars, ignition flare, links, hand-off and exit.
    await frame(-0.3, 0);
    await frame(0.25, 0);
    await frame(0.7, 0);
    await frame(1.5, 0);
    await frame(3.8, 0);
    await frame(4.4, 1);
    await frame(6.8, 1);
    await frame(8.5, 1);
    // The closing rest, and the same frames with Reduce Motion on.
    await frame(9.4, 1);
    await frame(1.5, 0, reduced: true);
    await frame(4.4, 1, reduced: true);
  });

  test('Constellation puts every word on its own star, in order, inside the canvas', () {
    final words = [
      for (var i = 0; i < 14; i++) LyricWord(text: 'word$i ', start: 1.0 + i * 0.3, end: 1.25 + i * 0.3),
    ];
    final lyrics = Lyrics(lines: [
      LyricLine(start: 1, end: 6, text: words.map((w) => w.text).join(), words: words, timing: LineTiming.source),
      const LyricLine(
        start: 7,
        end: 9,
        text: 'Solo',
        words: [LyricWord(text: 'Solo', start: 7.2, end: 8)],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 760);
    final figures = debugConstellationFigures(EffectStageArgs(
      lyrics: lyrics,
      lineIndex: 0,
      time: 0,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: canvas,
      settings: settings,
      preview: false,
    ));

    // A long line continues as further figures (at most ten stars each), with its own timestamps.
    expect(figures.length, greaterThanOrEqualTo(3));
    final allWords = [for (final f in figures) ...f.words];
    expect(allWords, [for (var i = 0; i < 14; i++) 'word$i', 'Solo']);
    for (var i = 0; i < figures.length; i++) {
      final f = figures[i];
      expect(f.words.length, lessThanOrEqualTo(10));
      expect(f.stars.length, f.words.length);
      for (final s in f.stars) {
        expect(s.dx, inInclusiveRange(0, canvas.width));
        expect(s.dy, inInclusiveRange(0, canvas.height));
      }
      // Stars read left to right, and alternate lanes from figure to figure.
      for (var j = 1; j < f.stars.length; j++) {
        expect(f.stars[j].dx, greaterThan(f.stars[j - 1].dx));
      }
      if (i + 1 < figures.length) {
        expect(f.end, lessThanOrEqualTo(figures[i + 1].start));
        final mid = f.stars.map((s) => s.dy).reduce((a, b) => a + b) / f.stars.length;
        final nextMid = figures[i + 1].stars.map((s) => s.dy).reduce((a, b) => a + b) / figures[i + 1].stars.length;
        expect((mid < canvas.height / 2) != (nextMid < canvas.height / 2), isTrue);
      }
    }
    expect(figures.first.start, 1.0);
    expect(figures.last.words, ['Solo']);
    expect(figures.last.start, 7.2);
  });
}
