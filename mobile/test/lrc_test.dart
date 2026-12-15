import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/lrc.dart';

void main() {
  group('LRC parser', () {
    test('parses metadata, offsets and repeated timestamps', () {
      final r = LrcParser.parse('''
[ti:Test Song]
[ar:Test Artist]
[offset:+500]
[00:01.00]Hello world
[00:05.25][00:09.00]Repeated line
''');
      expect(r.meta['ti'], 'Test Song');
      expect(r.meta['ar'], 'Test Artist');
      expect(r.lines.length, 3);
      expect(r.lines[0].start, closeTo(0.5, 1e-9));
      expect(r.lines[0].text, 'Hello world');
      expect(r.lines[1].start, closeTo(4.75, 1e-9));
      expect(r.lines[2].start, closeTo(8.5, 1e-9));
      expect(r.lines[1].text, 'Repeated line');
      expect(r.lines[2].text, 'Repeated line');
    });

    test('parses enhanced-LRC word tags and the trailing end stamp', () {
      final r = LrcParser.parse('[00:10.00]<00:10.00>Hello <00:10.50>world<00:11.20>');
      expect(r.lines, hasLength(1));
      final line = r.lines.single;
      expect(line.text, 'Hello world');
      expect(line.end, closeTo(11.20, 1e-9));
      expect(line.words, hasLength(2));
      expect(line.words[0].text, 'Hello ');
      expect(line.words[0].start, closeTo(10.0, 1e-9));
      expect(line.words[0].end, closeTo(10.5, 1e-9));
      expect(line.words[1].text, 'world');
      expect(line.words[1].start, closeTo(10.5, 1e-9));
      expect(line.words[1].end, closeTo(11.20, 1e-9));
    });

    test('moves leading spaces to the previous token and stamps an unstamped first word', () {
      final spaced = LrcParser.parse("[00:10.00]<00:10.00>I've<00:10.50> been<00:11.30>").lines.single;
      expect(spaced.text, "I've been");
      expect(spaced.words[0].text, "I've ");
      expect(spaced.words[1].text, 'been');

      final first = LrcParser.parse('[00:10.00]Oh <00:10.50>yeah<00:11.00>').lines.single;
      expect(first.words, hasLength(2));
      expect(first.words[0].text, 'Oh ');
      expect(first.words[0].start.isNaN, isTrue);
      expect(first.words[0].end, closeTo(10.5, 1e-9));
      expect(first.words[1].start, closeTo(10.5, 1e-9));
      expect(first.words[1].end, closeTo(11.0, 1e-9));
    });

    test('supports timestamp forms and rejects bad tags', () {
      expect(LrcParser.timestamp('00:01.5'), closeTo(1.5, 1e-9));
      expect(LrcParser.timestamp('01:02.25'), closeTo(62.25, 1e-9));
      expect(LrcParser.timestamp('01:02.345'), closeTo(62.345, 1e-9));
      expect(LrcParser.timestamp('01:02:50'), closeTo(62.5, 1e-9));
      expect(LrcParser.timestamp('1:02:03.25'), closeTo(3723.25, 1e-9));
      expect(LrcParser.timestamp('bad'), isNull);
      expect(LrcParser.timestamp('00:xx'), isNull);
    });
  });

  group('Lyricsfile parser', () {
    test('parses 2-space line / 6-space word YAML and fills word ends', () {
      final r = LyricsfileParser.parse('''
lines:
  - text: "Hello world"
    start_ms: 10000
    end_ms: 12000
    words:
      - text: Hello
        start_ms: 10000
      - text: World
        start_ms: 11000
  - text: 'Next line'
    start_ms: 12000
''');
      expect(r.instrumental, isFalse);
      expect(r.lines, hasLength(2));
      final first = r.lines[0];
      expect(first.text, 'Hello world');
      expect(first.start, closeTo(10.0, 1e-9));
      expect(first.end, closeTo(12.0, 1e-9));
      expect(first.words.map((w) => w.text).toList(), ['Hello', 'World']);
      expect(first.words[0].start, closeTo(10.0, 1e-9));
      expect(first.words[0].end, closeTo(11.0, 1e-9));
      expect(first.words[1].start, closeTo(11.0, 1e-9));
      expect(first.words[1].end, closeTo(12.0, 1e-9));
      expect(r.lines[1].text, 'Next line');
      expect(r.lines[1].start, closeTo(12.0, 1e-9));
    });

    test('parses instrumental and quoted scalars', () {
      final r = LyricsfileParser.parse('''
lines:
  instrumental: true
''');
      expect(r.instrumental, isTrue);
      expect(r.lines, isEmpty);

      final scalar = LyricsfileParser.parse('''
lines:
  - text: "It\\'s a \\"test\\""
    start_ms: 0
''');
      expect(scalar.lines.single.text, 'It\'s a "test"');
    });
  });
}
