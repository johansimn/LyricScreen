import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/style_catalog.dart';
import 'package:lyricscreen_mobile/ui/lyric_stage.dart';
import 'package:material_ui/material_ui.dart';

/// Hostile but valid lyric data for the chaos pass.
Lyrics _chaosLyrics() {
  const fragments = <String>[
    'hello',
    'supercalifragilisticexpialidocioussupercalifragilisticexpialidocious',
    '👩‍👩‍👧‍👦🎉🚀',
    'مرحبا',
    'שלום',
    '歌詞テスト',
    'e\u0301a\u0300',
    'a\u200Bb',
    'line\nbreak',
    '!!!???...',
    '"\'\\/@#\$%^&*()',
    '',
    '   ',
    'a\tb',
    '𝔘𝔫𝔦𝔠𝔬𝔡𝔢',
  ];
  final rng = math.Random(1337);
  final lines = <LyricLine>[];
  var start = 0.0;
  for (var lineIndex = 0; lineIndex < 10; lineIndex++) {
    final words = <LyricWord>[];
    final count = lineIndex == 0 ? 0 : 4 + rng.nextInt(7);
    var cursor = start;
    for (var i = 0; i < count; i++) {
      final text = fragments[rng.nextInt(fragments.length)];
      final duration = switch (rng.nextInt(6)) {
        0 => 0.0,
        1 => -0.25,
        2 => 1e-6,
        _ => 0.2 + rng.nextDouble() * 1.3,
      };
      final wordStart = switch (rng.nextInt(8)) {
        0 => cursor,
        1 => start,
        _ => cursor,
      };
      words.add(LyricWord(text: i + 1 < count ? '$text ' : text, start: wordStart, end: wordStart + duration));
      cursor += duration > 0 ? duration : 0.15;
      if (rng.nextInt(4) == 0) cursor = wordStart;
    }
    final next = start + (lineIndex == 0 ? 2.5 : 1.5 + rng.nextDouble() * 3.5);
    lines.add(LyricLine(
      start: start,
      end: next,
      text: words.map((w) => w.display).where((w) => w.isNotEmpty).join(' '),
      words: words,
      timing: LineTiming.refined,
    ));
    start = next;
  }
  // Duplicate start time and a very late line make the timeline irregular.
  lines.add(LyricLine(start: start, end: start + 2, text: 'duplicate start', words: const [], timing: LineTiming.source));
  lines.add(LyricLine(start: start, end: start + 5, text: '😀' * 80, words: [LyricWord(text: '😀' * 80, start: start, end: start + 5)], timing: LineTiming.source));
  return Lyrics(lines: lines, source: 'chaos');
}

void main() {
  testWidgets('chaos: all 41 styles survive hostile lyrics, odd sizes and extreme times', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 960));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    final lyrics = _chaosLyrics();
    const sizes = <Size>[
      Size(180, 220),
      Size(320, 480),
      Size(412, 915),
      Size(800, 360),
      Size(1440, 900),
      Size(2560, 700),
    ];
    const times = <double>[-1e6, -0.5, 0.0, 0.001, 2.5, 4.0, 9.9, 19.0, 30.0, 1e6, 1e12];
    final rng = math.Random(42);
    final failures = <String>[];

    const scales = <double>[1.6, 0.6, 1.0, 1.6, 0.6, 1.0];
    for (final style in StyleID.values) {
      for (var round = 0; round < 12; round++) {
        final size = sizes[round % sizes.length];
        final time = times[(style.index + round * 3 + rng.nextInt(3)) % times.length];
        settings.setReduceMotion(round >= 6);
        settings.setTextScale(scales[round % scales.length]);
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: LyricStage(
                  style: style,
                  lyrics: lyrics,
                  time: time,
                  colors: palette.lyrics,
                  albumBackground: round.isEven ? palette.background : null,
                  settings: settings,
                  preview: size.width <= 180,
                ),
              ),
            ),
          ),
        ));
        await tester.pump();
        final exception = tester.takeException();
        if (exception != null) failures.add('${style.name} round $round size $size time $time: $exception');
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  testWidgets('chaos: empty, instrumental and unsynced lyrics render in every style', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 960));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    final variants = <Lyrics>[
      const Lyrics(lines: []),
      const Lyrics(lines: [], source: 'Instrumental'),
      Lyrics(
        lines: [
          LyricLine(start: 0, end: 10, text: 'unsynced line', words: const [], timing: LineTiming.source),
          LyricLine(start: 10, end: 20, text: 'second unsynced line ' * 20, words: const [], timing: LineTiming.source),
        ],
        source: 'unsynced',
      ),
    ];
    final failures = <String>[];
    for (final style in StyleID.values) {
      for (var i = 0; i < variants.length; i++) {
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SizedBox(
              width: 412,
              height: 915,
              child: LyricStage(
                style: style,
                lyrics: variants[i],
                time: i.toDouble(),
                colors: palette.lyrics,
                albumBackground: palette.background,
                settings: settings,
              ),
            ),
          ),
        ));
        await tester.pump();
        final exception = tester.takeException();
        if (exception != null) failures.add('${style.name} variant $i: $exception');
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
