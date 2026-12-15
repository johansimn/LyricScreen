import 'models.dart';

/// Parsed LRC data: timed lines plus metadata tags such as `ti`, `ar` and `offset`.
class LrcParseResult {
  const LrcParseResult(this.lines, this.meta);
  final List<TimedLine> lines;
  final Map<String, String> meta;
}

/// Parsed Lyricsfile data (LRCLIB's YAML subset).
class LyricsfileParseResult {
  const LyricsfileParseResult(this.lines, this.instrumental);
  final List<TimedLine> lines;
  final bool instrumental;
}

/// Parses `[mm:ss.xx]` lines, several stamps per line, `[offset:±ms]`, metadata tags, and
/// enhanced-LRC word stamps `<mm:ss.xx>`. Lines with no text are kept (they mark gaps).
///
/// Port of LyricScreen's Swift `LRC.parse` with the same timestamp and word-tag rules.
class LrcParser {
  static LrcParseResult parse(String source) {
    final meta = <String, String>{};
    final out = <TimedLine>[];
    for (final raw0 in source.split(RegExp(r'\r\n|\n|\r'))) {
      var rest = raw0;
      final stamps = <double>[];
      while (rest.startsWith('[')) {
        final close = rest.indexOf(']');
        if (close < 0) break;
        final tag = rest.substring(1, close);
        final after = rest.substring(close + 1);
        final t = timestamp(tag);
        if (t != null) {
          stamps.add(t);
          rest = after;
          continue;
        }
        if (stamps.isEmpty) {
          final colon = tag.indexOf(':');
          if (colon >= 0) {
            meta[tag.substring(0, colon).trim().toLowerCase()] =
                tag.substring(colon + 1).trim();
          }
        }
        rest = after;
        break;
      }
      if (stamps.isEmpty) continue;
      final parsed = _wordTags(rest);
      for (final s in stamps) {
        final shift = s - stamps.first;
        out.add(TimedLine(
          start: s,
          end: parsed.end == null ? null : parsed.end! + shift,
          text: parsed.text,
          words: parsed.words
              .map((w) => LyricWord(
                    text: w.text,
                    start: w.start + shift,
                    end: w.end + shift,
                  ))
              .toList(),
        ));
      }
    }
    final offset = (double.tryParse(meta['offset'] ?? '') ?? 0) / 1000;
    if (offset != 0) {
      for (final line in out) {
        line.start -= offset;
        if (line.end != null) line.end = line.end! - offset;
        for (var i = 0; i < line.words.length; i++) {
          line.words[i] = line.words[i].copyWith(
            start: line.words[i].start - offset,
            end: line.words[i].end - offset,
          );
        }
      }
    }
    // Dart's List.sort is not guaranteed stable; merge equal stamps by original index.
    final indexed = out.asMap().entries.toList()
      ..sort((a, b) {
        final byStart = a.value.start.compareTo(b.value.start);
        return byStart != 0 ? byStart : a.key.compareTo(b.key);
      });
    return LrcParseResult(indexed.map((e) => e.value).toList(), meta);
  }

  /// `mm:ss`, `mm:ss.x`, `mm:ss.xx`, `mm:ss.xxx`, `mm:ss:xx`, `h:mm:ss.xx`.
  static double? timestamp(String s) {
    final parts = s.split(':');
    if (parts.length < 2 || parts.length > 3 || parts.any((p) => p.isEmpty)) return null;
    double? num(String p) {
      if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(p)) return null;
      return double.tryParse(p);
    }

    final a = num(parts[0]);
    final b = num(parts[1]);
    if (a == null || b == null) return null;
    if (parts.length == 2) return a * 60 + b;
    final c = num(parts[2]);
    if (c == null) return null;
    if (parts[2].contains('.') || parts[1].contains('.')) {
      return a * 3600 + b * 60 + c; // h:mm:ss.xx
    }
    // mm:ss:xx (or mm:ss:xxx): the last field is a fraction of a second.
    return a * 60 + b + c / _pow10(parts[2].length);
  }

  static double _pow10(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }

  static _ParsedWords _wordTags(String input) {
    if (!input.contains('<')) {
      return _ParsedWords(input.trim(), const [], null);
    }
    final pieces = <({double? start, String text})>[(start: null, text: '')];
    var rest = input;
    while (true) {
      final open = rest.indexOf('<');
      if (open < 0) break;
      pieces[pieces.length - 1] =
          (start: pieces.last.start, text: pieces.last.text + rest.substring(0, open));
      final close = rest.indexOf('>', open + 1);
      final t = close >= 0 ? timestamp(rest.substring(open + 1, close)) : null;
      if (t == null) {
        pieces[pieces.length - 1] =
            (start: pieces.last.start, text: '${pieces.last.text}<');
        rest = rest.substring(open + 1);
        continue;
      }
      pieces.add((start: t, text: ''));
      rest = rest.substring(close + 1);
    }
    pieces[pieces.length - 1] =
        (start: pieces.last.start, text: pieces.last.text + rest);

    // Move leading spaces onto the previous token ("<t>I've<t> been" -> "I've " + "been").
    for (var i = 1; i < pieces.length; i++) {
      final text = pieces[i].text;
      final leadMatch = RegExp(r'^ +').firstMatch(text);
      if (leadMatch != null) {
        final lead = leadMatch.group(0)!;
        pieces[i] = (start: pieces[i].start, text: text.substring(lead.length));
        pieces[i - 1] = (start: pieces[i - 1].start, text: pieces[i - 1].text + lead);
      }
    }
    double? end;
    if (pieces.length > 1 && pieces.last.start != null && pieces.last.text.isEmpty) {
      end = pieces.removeLast().start;
    }
    final timed = <({String text, double? start})>[];
    for (var i = 0; i < pieces.length; i++) {
      final p = pieces[i];
      if (p.text.isEmpty && i == 0) continue;
      timed.add((text: p.text, start: p.start));
    }
    final words = <LyricWord>[];
    for (var i = 0; i < timed.length; i++) {
      final st = timed[i].start;
      if (st == null) continue; // untimed lead text: timed by the line start later.
      final next = i + 1 < timed.length ? timed[i + 1].start : end;
      words.add(LyricWord(text: timed[i].text, start: st, end: next ?? st));
    }
    final text = timed.map((p) => p.text).join().trim();
    if (words.length < timed.length && words.isNotEmpty) {
      words.insert(0, LyricWord(text: timed.first.text, start: double.nan, end: words.first.start));
    }
    return _ParsedWords(text, words, end);
  }
}

class _ParsedWords {
  const _ParsedWords(this.text, this.words, this.end);
  final String text;
  final List<LyricWord> words;
  final double? end;
}

/// Reads the `lines:` section of an LRCLIB Lyricsfile (block-style YAML subset).
///
/// Handles line fields at the line indent and nested word fields at a deeper indent, plus plain,
/// single-quoted and double-quoted scalars. This also accepts the 2-space line / 6-space word
/// layout that LRCLIB returns.
class LyricsfileParser {
  static LyricsfileParseResult parse(String yaml) {
    final lines = <TimedLine>[];
    var instrumental = false;
    var inLines = false;
    var inWords = false;
    int? lineIndent;
    int? wordIndent;

    for (final raw in yaml.split(RegExp(r'\r\n|\n|\r'))) {
      final indent = raw.length - raw.trimLeft().length;
      var body = raw.substring(indent);
      if (indent == 0 && !body.startsWith('- ')) {
        inLines = body.startsWith('lines:');
        inWords = false;
        lineIndent = null;
        wordIndent = null;
      }
      if (indent == 2 && body.startsWith('instrumental:')) {
        instrumental = body.endsWith('true');
      }
      if (!inLines) continue;
      if (body.trim().isEmpty || body.startsWith('#')) continue;

      final item = body.startsWith('- ');
      if (item) body = body.substring(2);
      final colon = body.indexOf(':');
      if (colon < 0) continue;
      final key = body.substring(0, colon).trim();
      final value = _scalar(body.substring(colon + 1));

      // A new top-level line item.
      if (item && key == 'text' && (wordIndent == null || indent <= wordIndent - 4 || !inWords)) {
        if (lineIndent == null || indent <= lineIndent) {
          lineIndent = indent;
          lines.add(TimedLine(start: 0, text: value));
          inWords = false;
          wordIndent = null;
          continue;
        }
      }
      if (!inLines || lines.isEmpty) continue;
      final line = lines.last;
      if (!item && key == 'words') {
        inWords = true;
        continue;
      }
      if (inWords) {
        if (item && key == 'text') {
          wordIndent ??= indent;
          if (indent < wordIndent) {
            // A line item at the line indent ends the words list.
            inWords = false;
            lineIndent = indent;
            lines.add(TimedLine(start: 0, text: value));
            lineIndent = indent;
            continue;
          }
          line.words.add(LyricWord(text: value, start: 0, end: double.nan));
          continue;
        }
        if (key == 'start_ms' || key == 'end_ms') {
          if (line.words.isEmpty) continue;
          final v = double.tryParse(value);
          if (v == null) continue;
          final last = line.words.last;
          line.words[line.words.length - 1] = key == 'start_ms'
              ? last.copyWith(start: v / 1000)
              : last.copyWith(end: v / 1000);
          continue;
        }
      }
      if (key == 'start_ms') {
        line.start = (double.tryParse(value) ?? 0) / 1000;
      } else if (key == 'end_ms') {
        line.end = double.tryParse(value) == null ? null : double.parse(value) / 1000;
      } else if (item && key == 'text' && !inWords) {
        // Fallback for a line item after words or unusual indentation.
        lineIndent ??= indent;
        lines.add(TimedLine(start: 0, text: value));
        inWords = false;
        wordIndent = null;
      }
    }

    // Words carry only start_ms today: each word ends where the next begins, the last at the line end.
    for (final line in lines) {
      if (line.words.isEmpty) continue;
      final w = line.words;
      for (var j = 0; j < w.length; j++) {
        if (w[j].end.isNaN) {
          final end = j + 1 < w.length ? w[j + 1].start : (line.end ?? w[j].start + 0.4);
          w[j] = w[j].copyWith(end: end);
        }
        if (w[j].start.isNaN) w[j] = w[j].copyWith(start: line.start);
      }
    }
    final indexed = lines.asMap().entries.toList()
      ..sort((a, b) {
        final byStart = a.value.start.compareTo(b.value.start);
        return byStart != 0 ? byStart : a.key.compareTo(b.key);
      });
    return LyricsfileParseResult(indexed.map((e) => e.value).toList(), instrumental);
  }

  static String _scalar(String s) {
    final t = s.trimLeft();
    if (t.length >= 2 && t.startsWith("'") && t.endsWith("'")) {
      return t.substring(1, t.length - 1).replaceAll("''", "'");
    }
    if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) {
      final out = StringBuffer();
      var esc = false;
      for (final ch in t.substring(1, t.length - 1).split('')) {
        if (esc) {
          out.write(ch == 'n' ? '\n' : ch == 't' ? '\t' : ch);
          esc = false;
        } else if (ch == r'\') {
          esc = true;
        } else {
          out.write(ch);
        }
      }
      return out.toString();
    }
    return t.trim();
  }
}
