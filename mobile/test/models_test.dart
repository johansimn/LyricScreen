import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/word_timing.dart';

void main() {
  group('Word reveal model', () {
    test('word progress runs from 0 to 1 and line lookup follows the song', () {
      final lyrics = StyleSample.lyrics;
      final line = lyrics.lines[1];
      final word = line.words[0];
      expect(word.progressAt(word.start - 0.01), 0);
      expect(word.progressAt((word.start + word.end) / 2), closeTo(0.5, 0.01));
      expect(word.progressAt(word.end + 0.01), 1);
      expect(lyrics.lineIndexAt(4.0), 0);
      expect(lyrics.lineIndexAt(4.95), 1);
      expect(lyrics.timing, LyricTiming.word);
      expect(lyrics.hasSourceWordTiming, isTrue);
      expect(lyrics.lines[1].words.map((w) => w.display).toList(), ['See', 'how', 'the', 'words', 'move']);
    });

    test('line-timed lyrics report estimated timing after word resolution', () {
      final resolved = WordTimingEstimator().resolve([
        TimedLine(start: 1, end: 3, text: 'Hello world'),
      ], duration: 4);
      expect(resolved.timing, LyricTiming.line);
      expect(resolved.lines.single.words, hasLength(2));
      expect(resolved.lines.single.words.first.start, closeTo(1, 1e-9));
    });

    test('unsynced lyrics distribute estimated word timing across duration for playback', () {
      const plain = Lyrics(
        lines: [
          LyricLine(start: 0, end: 0, text: 'First plain line', words: [], timing: LineTiming.source),
          LyricLine(start: 0, end: 0, text: 'Second plain line', words: [], timing: LineTiming.source),
        ],
        source: 'LRCLIB (unsynced)',
        estimatedDuration: 60.0,
      );
      final staged = plain.estimatedForPlayback();
      expect(staged.isUnsynced, isTrue);
      expect(staged.lines, hasLength(2));
      expect(staged.lines[0].words, hasLength(3));
      expect(staged.lines[1].start, greaterThan(staged.lines[0].start));
      expect(staged.lines[1].end, lessThanOrEqualTo(60.0));
    });
  });
}
