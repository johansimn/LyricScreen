import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/constellation_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Constellation renders its figures: approach, ignition, links, labels and exit frames', (tester) async {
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

    Future<void> frame(double time, int line, {bool reduced = false, bool fullScreen = false}) async {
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
                  fullScreen: fullScreen,
                  topInset: fullScreen ? 47 : 0,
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
    // Full Screen: the galaxy, meteors and the safe-area top.
    for (final t in [0.25, 1.5, 3.2, 4.4, 5.6, 6.8]) {
      await frame(t, t < 4 ? 0 : 1, fullScreen: true);
    }
  });

  test('Constellation traces each line as a real constellation, its newest word biggest', () {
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
    List<FigureProbe> figuresWith({bool reduced = false}) {
      settings.setReduceMotion(reduced);
      return debugConstellationFigures(EffectStageArgs(
        lyrics: lyrics,
        lineIndex: 0,
        time: 0,
        colors: palette.lyrics,
        albumBackground: palette.background,
        canvas: canvas,
        settings: settings,
        preview: false,
      ));
    }

    final figures = figuresWith();
    // ConstellationStyle.catalog: a line of up to 15 words is one figure with enough stars.
    const names = [
      'ARIES · THE RAM', 'CANCER · THE CRAB', 'LIBRA · THE SCALES', 'CASSIOPEIA · THE QUEEN', 'CYGNUS · THE SWAN',
      'LYRA · THE LYRE', 'GEMINI · THE TWINS', 'PISCES · THE FISH', 'CAPRICORNUS · THE SEA GOAT', 'LEO · THE LION',
      'VIRGO · THE MAIDEN', 'TAURUS · THE BULL', 'ORION · THE HUNTER', 'PEGASUS · THE WINGED HORSE',
      'URSA MAJOR · THE GREAT BEAR', 'SAGITTARIUS · THE ARCHER', 'AQUARIUS · THE WATER BEARER', 'DRACO · THE DRAGON',
      'SCORPIUS · THE SCORPION',
    ];
    expect(figures.length, 2);
    expect([for (final f in figures) ...f.words], [for (var i = 0; i < 14; i++) 'word$i', 'Solo']);
    expect(figures.first.caption, anyOf('DRACO · THE DRAGON', 'SCORPIUS · THE SCORPION'));
    expect(figures.first.caption, isNot(figures.last.caption));
    for (var i = 0; i < figures.length; i++) {
      final f = figures[i];
      expect(names, contains(f.caption));
      expect(f.stars.length, f.words.length);
      expect(f.guideStars.length, greaterThanOrEqualTo(f.words.length));
      // Every word ignites its own star of the figure's map, all inside the Mac's safe area.
      expect(f.stars.toSet().length, f.stars.length);
      for (final s in f.stars) {
        expect(f.guideStars, contains(s));
      }
      for (final g in f.guideStars) {
        expect(g.dx, inInclusiveRange(canvas.width * 0.14 - 1e-9, canvas.width * 0.86 + 1e-9));
        expect(g.dy, inInclusiveRange(canvas.height * 0.17 - 1e-9, canvas.height * 0.83 + 1e-9));
      }
      for (final l in f.labels) {
        expect(l.dx, inInclusiveRange(0, canvas.width));
        expect(l.dy, inInclusiveRange(0, canvas.height));
      }
      if (i + 1 < figures.length) expect(f.end, lessThanOrEqualTo(figures[i + 1].start));
    }
    expect(figures.first.start, 1.0);
    expect(figures.last.words, ['Solo']);
    expect(figures.last.start, 7.2);

    // The word being sung is the big one (up to 1.46 times the type, less for a word too wide for
    // that); the words before it have shrunk back.
    final line = figures.first;
    for (var k = 1; k < 14; k++) {
      final scales = line.labelScales(1.0 + k * 0.3 + 0.15);
      expect(scales[k], greaterThan(1.1), reason: 'word$k is sung');
      for (var j = 0; j < k; j++) {
        expect(scales[j], lessThan(0.8), reason: 'word$j while word$k is sung');
        expect(scales[k], greaterThan(1.5 * scales[j]), reason: 'word$k against word$j');
      }
      for (var j = k + 1; j < 14; j++) {
        expect(scales[j], 0, reason: 'word$j is not sung yet');
      }
    }
    // Once the line is over every word is small.
    for (final s in line.labelScales(line.end + 0.3)) {
      expect(s, lessThanOrEqualTo(0.72 + 1e-9));
    }
    // The newest word springs up; with Reduce Motion it holds its size instead.
    final sung = 1.0 + 3 * 0.3;
    expect(line.labelScales(sung + 0.02)[3], lessThan(line.labelScales(sung + 0.2)[3]));
    final still = figuresWith(reduced: true).first;
    expect(still.labelScales(sung + 0.02)[3], closeTo(still.labelScales(sung + 0.2)[3], 1e-9));
  });
}

typedef FigureProbe = ({
  String caption,
  double start,
  double end,
  double leave,
  List<String> words,
  List<Offset> stars,
  List<Offset> labels,
  List<Offset> guideStars,
  List<double> Function(double t) labelScales,
});
