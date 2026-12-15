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
  });
}
