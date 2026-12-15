import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/word_timing.dart';

void main() {
  group('WordTimingEstimator', () {
    test('distributes line-timed words in order inside the line window', () {
      final lyrics = WordTimingEstimator().resolve([
        TimedLine(start: 1.0, text: 'Hello world'),
        TimedLine(start: 3.5, text: 'Again now'),
      ], duration: 6.0);
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.timing, LyricTiming.line);
      final first = lyrics.lines[0];
      expect(first.timing, LineTiming.estimated);
      expect(first.words.map((w) => w.text).toList(), ['Hello ', 'world']);
      expect(first.words.first.start, closeTo(1.0, 1e-9));
      for (var i = 0; i < first.words.length; i++) {
        expect(first.words[i].end, greaterThan(first.words[i].start));
        expect(first.words[i].start, lessThan(3.5));
        if (i > 0) expect(first.words[i].start, greaterThanOrEqualTo(first.words[i - 1].end - 1e-9));
      }
      final second = lyrics.lines[1];
      expect(second.words.first.start, closeTo(3.5, 1e-9));
      expect(second.words.last.end, lessThanOrEqualTo(6.0));
    });

    test('holds the last word instead of stretching it across an instrumental gap', () {
      final lyrics = WordTimingEstimator().resolve([
        TimedLine(start: 0.0, text: 'One two'),
        TimedLine(start: 8.0, text: 'Three four'),
        TimedLine(start: 14.0, text: 'Five six'),
        TimedLine(start: 20.0, text: 'Seven eight'),
      ], duration: 24.0);
      final first = lyrics.lines.first;
      expect(first.words.last.end - first.words.last.start, lessThanOrEqualTo(0.900001));
      expect(first.words.last.end, lessThan(5.0));
      expect(lyrics.lines[0].end, closeTo(8.0, 1e-9));
    });

    test('explicit line ends use one-unit last bonus and do not leave a gap fraction', () {
      final lines = WordTimingEstimator().resolve([
        TimedLine(start: 0.0, end: 2.0, text: 'Short line'),
        TimedLine(start: 2.0, text: 'Next line'),
      ], duration: 5.0).lines;
      expect(lines.first.words.last.end, lessThanOrEqualTo(2.0 + 1e-9));
      expect(lines.first.timing, LineTiming.estimated);
    });

    test('keeps source word timing and fills an unstamped first word', () {
      final lines = WordTimingEstimator().resolve([
        TimedLine(start: 5.0, end: 6.2, text: 'Oh yeah', words: [
          LyricWord(text: 'Oh ', start: double.nan, end: 5.5),
          LyricWord(text: 'yeah', start: 5.5, end: 6.2),
        ]),
      ], duration: 7.0).lines;
      expect(lines.single.timing, LineTiming.source);
      expect(lines.single.words.first.start, closeTo(5.0, 1e-9));
    });

    test('handles min-word squeezing on dense lines', () {
      final words = WordTimingEstimator().distribute(
        WordTimingEstimator.tokenize('a b c d e f g h'),
        from: 0.0,
        to: 0.4,
        cap: 0.55,
        fraction: 1.0,
        lastBonus: 1.0,
      );
      expect(words, hasLength(8));
      for (final w in words) {
        expect(w.end - w.start, closeTo(0.05, 1e-9));
      }
      expect(words.last.end, closeTo(0.4, 1e-9));
    });

    test('tokenizer handles punctuation, interjections and CJK', () {
      final tokens = WordTimingEstimator.tokenize('Hello, world!');
      expect(tokens.map((t) => t.text).toList(), ['Hello, ', 'world!']);
      expect(tokens[0].pause, 0.6);
      expect(tokens[1].pause, 1.0);
      expect(WordTimingEstimator.tokenize('Oh baby').first.weight,
          greaterThan(WordTimingEstimator.tokenize('cat dog').first.weight));
      expect(WordTimingEstimator.tokenize('你好世界'), hasLength(4));
    });

    test('syllable counter covers common silent endings', () {
      expect(WordTimingEstimator.syllables('hello'), 2);
      expect(WordTimingEstimator.syllables('love'), 1);
      expect(WordTimingEstimator.syllables('little'), 2);
      expect(WordTimingEstimator.syllables('wanted'), 2);
      expect(WordTimingEstimator.syllables('radio'), 3);
    });
  });

  group('OnsetRefiner', () {
    test('snaps estimated starts to nearby vocal onsets and stays ordered', () {
      final line = LyricLine(
        start: 0.0,
        end: 2.0,
        text: 'one two three',
        timing: LineTiming.estimated,
        words: const [
          LyricWord(text: 'one ', start: 0.10, end: 0.60),
          LyricWord(text: 'two ', start: 0.70, end: 1.20),
          LyricWord(text: 'three', start: 1.30, end: 1.80),
        ],
      );
      final refined = OnsetRefiner().refine(line, [0.12, 0.75, 1.38]);
      expect(refined.timing, LineTiming.refined);
      expect(refined.words[0].start, closeTo(0.12, 1e-6));
      expect(refined.words[1].start, closeTo(0.75, 1e-6));
      expect(refined.words[2].start, closeTo(1.38, 1e-6));
      expect(refined.words[2].end, closeTo(1.80, 1e-9));
    });

    test('leaves non-estimated or single-word lines alone', () {
      final source = LyricLine(
        start: 0,
        end: 1,
        text: 'hi',
        timing: LineTiming.source,
        words: const [LyricWord(text: 'hi', start: 0, end: 1)],
      );
      expect(identical(OnsetRefiner().refine(source, [0.2]), source), isTrue);
    });
  });
}
