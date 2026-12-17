import 'dart:math' as math;

import 'models.dart';

/// Turns line-timed lyrics into word-timed ones.
///
/// Each word gets a weight (syllables + a little for length); punctuation adds a pause after the
/// word. The line's time window is shared out by weight, the last word getting a large bonus
/// (held note + breath), capped at the song's local pace so a long instrumental gap holds the last
/// word instead of stretching it. Port of LyricScreen's Swift `WordTimingEstimator`.
class WordTimingEstimator {
  WordTimingEstimator({
    this.minWord = 0.12,
    this.maxUnit = 0.55,
    this.maxLastFill = 0.9,
    this.capFactor = 1.1,
    this.lastWordBonus = 3.0,
    this.singFraction = 1.0,
    this.lastWordBonusWithEnd = 1.0,
    this.defaultLastLine = 6.0,
  });

  final double minWord;
  final double maxUnit;
  final double maxLastFill;
  final double capFactor;
  final double lastWordBonus;
  final double singFraction;
  final double lastWordBonusWithEnd;
  final double defaultLastLine;

  Lyrics resolve(List<TimedLine> lines, {double? duration}) {
    if (lines.isEmpty) return Lyrics.empty;
    final windows = List<(double, double)>.generate(lines.length, (i) {
      final s = lines[i].start;
      final next = i + 1 < lines.length ? lines[i + 1].start : (duration ?? s + defaultLastLine);
      final explicit = lines[i].end;
      final end = math.max(s + 0.05, math.min(next, explicit == null ? next : math.max(explicit, s + 0.05)));
      return (s, end);
    });
    final tokens = lines.map((l) => tokenize(l.text)).toList();
    final rates = List<double?>.generate(lines.length, (i) {
      if (i + 1 >= lines.length || tokens[i].isEmpty || lines[i].words.isNotEmpty) return null;
      final bonus = lines[i].end == null ? lastWordBonus : lastWordBonusWithEnd;
      final u = units(tokens[i], bonus);
      return u > 0 ? (windows[i].$2 - windows[i].$1) * singFraction / u : null;
    });
    final allRates = rates.whereType<double>().toList()..sort();
    final songPace = allRates.isEmpty ? 0.3 : allRates[allRates.length ~/ 2];

    final out = <LyricLine>[];
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final lineEnd = i + 1 < lines.length ? lines[i + 1].start : windows[i].$2;
      if (l.words.isNotEmpty) {
        final words = l.words.map((w) => w.start.isNaN ? w.copyWith(start: l.start) : w).toList();
        out.add(LyricLine(
          start: l.start,
          end: lineEnd,
          text: l.text,
          words: words,
          timing: LineTiming.source,
        ));
        continue;
      }
      final from = math.max(0, i - 7);
      final to = math.min(lines.length - 1, i + 7);
      final localRates = <double>[];
      for (var index = from; index <= to; index++) {
        if (index != i && tokens[index].length >= 2) {
          final r = rates[index];
          if (r != null) localRates.add(r);
        }
      }
      localRates.sort();
      final pace = localRates.isEmpty ? songPace : localRates[localRates.length ~/ 2];
      final cap = math.min(maxUnit, pace * capFactor);
      final words = distribute(
        tokens[i],
        from: windows[i].$1,
        to: windows[i].$2,
        cap: cap,
        fraction: l.end == null ? singFraction : 1,
        lastBonus: l.end == null ? lastWordBonus : lastWordBonusWithEnd,
      );
      out.add(LyricLine(
        start: l.start,
        end: lineEnd,
        text: l.text,
        words: words,
        timing: words.isEmpty ? LineTiming.source : LineTiming.estimated,
      ));
    }
    return Lyrics(lines: out);
  }

  double units(List<WordToken> t, double lastBonus) {
    var sum = 0.0;
    for (var i = 0; i < t.length; i++) {
      sum += t[i].weight + (i < t.length - 1 ? t[i].pause : 0);
    }
    return sum + lastBonus;
  }

  /// `fraction` < 1 leaves a breath at the end of the window; pass 1 when `end` is where the
  /// singing really stops.
  List<LyricWord> distribute(
    List<WordToken> tokens, {
    required double from,
    required double to,
    required double cap,
    required double fraction,
    required double lastBonus,
  }) {
    if (tokens.isEmpty) return const [];
    final n = tokens.length;
    final weights = tokens.map((t) => t.weight).toList();
    weights[n - 1] += lastBonus;
    final pauses = List<double>.generate(n, (i) => i < n - 1 ? tokens[i].pause : 0);
    final total = weights.fold<double>(0, (a, b) => a + b) + pauses.fold<double>(0, (a, b) => a + b);
    final window = to - from;
    final unit = math.min(window * fraction / total, cap);
    var dur = weights.map((w) => w * unit).toList();
    var gap = pauses.map((p) => p * unit).toList();
    final singable = math.min(window, unit * total);
    if (n * minWord >= singable) {
      dur = List<double>.filled(n, singable / n);
      gap = List<double>.filled(n, 0);
    } else {
      final pauseTime = gap.fold<double>(0, (a, b) => a + b);
      var budget = singable - pauseTime;
      if (budget < n * minWord) {
        final scale = math.max(0.0, (singable - n * minWord) / math.max(pauseTime, 1e-9));
        gap = gap.map((g) => g * scale).toList();
        budget = singable - gap.fold<double>(0, (a, b) => a + b);
      }
      final fixed = <int>{};
      for (var pass = 0; pass <= n; pass++) {
        final free = [for (var k = 0; k < n; k++) if (!fixed.contains(k)) k];
        if (free.isEmpty) break;
        final freeBudget = budget - fixed.length * minWord;
        final freeWeight = free.fold<double>(0, (a, k) => a + weights[k]);
        for (final k in free) {
          dur[k] = weights[k] / freeWeight * freeBudget;
        }
        final short = free.where((k) => dur[k] < minWord).toList();
        if (short.isEmpty) break;
        for (final k in short) {
          fixed.add(k);
          dur[k] = minWord;
        }
      }
    }
    var t = from;
    final words = <LyricWord>[];
    for (var k = 0; k < n; k++) {
      final fill = k == n - 1 ? math.min(dur[k], math.max(minWord, maxLastFill)) : dur[k];
      words.add(LyricWord(text: tokens[k].text, start: t, end: t + fill));
      t += dur[k] + gap[k];
    }
    return words;
  }

  static const Set<String> interjections = {
    'oh', 'ooh', 'oooh', 'ah', 'ahh', 'aah', 'whoa', 'woah', 'yeah', 'hey',
    'la', 'na', 'mm', 'mmm', 'uh', 'ay', 'ayy', 'eh', 'baby',
  };

  /// Splits a line into display tokens (trailing spaces kept). CJK / kana / Hangul are split per
  /// character since they are written without spaces and are roughly one syllable each.
  static List<WordToken> tokenize(String line) {
    final raw = <String>[];
    var current = '';
    for (final ch in _chars(line)) {
      if (ch == ' ') {
        current += ch;
        continue;
      }
      if (current.endsWith(' ') || (isCJK(ch) && current.isNotEmpty)) {
        raw.add(current);
        current = '';
      }
      current += ch;
      if (isCJK(ch)) {
        raw.add(current);
        current = '';
      }
    }
    if (current.isNotEmpty) raw.add(current);

    // Merge stray punctuation-only tokens ("—", "...") into the previous word.
    final merged = <String>[];
    for (final r in raw) {
      if (_hasWordChar(r) || merged.isEmpty) {
        merged.add(r);
      } else {
        merged[merged.length - 1] += r;
      }
    }
    var inParens = false;
    return merged.map((text) {
      final core = text.trim();
      if (core.startsWith('(')) inParens = true;
      var w = syllables(core) + 0.25 + 0.04 * _letters(core).length;
      if (interjections.contains(_letters(core).toLowerCase())) w += 0.8;
      if (inParens) w *= 0.8; // backing vocals / ad-libs are usually quick
      if (core.endsWith(')')) inParens = false;
      return WordToken(text: text, weight: w, pause: pauseAfter(core));
    }).toList();
  }

  static double pauseAfter(String word) {
    final chars = _chars(word);
    if (chars.isEmpty) return 0;
    String last = chars.last;
    for (var i = chars.length - 1; i >= 0; i--) {
      final c = chars[i];
      if (!_isLetterOrNumber(c) && c != "'" && c != ')' && c != '"') {
        last = c;
        break;
      }
    }
    if (last == ',') return 0.6;
    if (last == '.' || last == '!' || last == '?' || last == ';' || last == ':' || last == '。' || last == '！' || last == '？') {
      return word.endsWith('...') ? 0.8 : 1.0;
    }
    if (last == '…' || last == '—' || last == '–' || last == '-') return 0.8;
    if (last == '、' || last == '，') return 0.6;
    return 0;
  }

  static bool isCJK(String ch) {
    if (ch.isEmpty) return false;
    final v = ch.runes.first;
    return (v >= 0x3040 && v <= 0x30FF) ||
        (v >= 0x3400 && v <= 0x9FFF) ||
        (v >= 0xAC00 && v <= 0xD7AF) ||
        (v >= 0xF900 && v <= 0xFAFF);
  }

  static bool _isLetterOrNumber(String ch) {
    if (ch.isEmpty) return false;
    final v = ch.runes.first;
    return (v >= 48 && v <= 57) ||
        (v >= 65 && v <= 90) ||
        (v >= 97 && v <= 122) ||
        isCJK(ch) ||
        (v >= 0x00C0 && v <= 0x02FF) ||
        (v >= 0x0370 && v <= 0x1FFF) ||
        (v >= 0x2C00 && v <= 0xD7FF) ||
        (v >= 0xF900 && v <= 0xFAFF);
  }

  static bool _hasWordChar(String s) => _chars(s).any(_isLetterOrNumber);

  static String _letters(String s) => _chars(s).where(_isLetterOrNumber).join();

  static List<String> _chars(String s) => s.runes.map(String.fromCharCode).toList();

  /// English-leaning syllable count; also a fair proxy for other Latin-script languages.
  static double syllables(String word) {
    final cjk = _chars(word).where(isCJK).length;
    if (cjk > 0) return cjk.toDouble();
    final digits = word.runes.where((r) => r >= 48 && r <= 57).length;
    final folded = _foldDiacritics(word.toLowerCase());
    final w = _chars(folded).where((c) => _isAsciiLetter(c)).toList();
    if (w.isEmpty) return digits > 0 ? digits * 1.5 : 0.5;
    bool vowel(int i) => 'aeiouy'.contains(w[i]) && !(w[i] == 'y' && i == 0);
    var count = 0;
    for (var i = 0; i < w.length; i++) {
      if (vowel(i) && (i == 0 || !vowel(i - 1))) count++;
    }
    final s = w.join();
    for (final pair in const ['ia', 'io', 'eo', 'iu', 'uo', 'ua']) {
      var start = 0;
      while (true) {
        final idx = s.indexOf(pair, start);
        if (idx < 0) break;
        final prev = idx > 0 ? s[idx - 1] : ' ';
        if (!'tscx'.contains(prev)) count++;
        start = idx + 2;
      }
    }
    if (count > 1) {
      final n = w.length;
      if (s.endsWith('e') &&
          (!s.endsWith('le') || (n > 2 && 'aeiou'.contains(w[n - 3]))) &&
          !s.endsWith('ee') &&
          !s.endsWith('ie') &&
          !s.endsWith('ye')) {
        count--;
      } else if (s.endsWith('es') && n > 2 && !'sxzhcg'.contains(w[n - 3]) && !'aeiou'.contains(w[n - 3])) {
        count--;
      } else if (s.endsWith('ed') && n > 2 && !'td'.contains(w[n - 3])) {
        count--;
      }
    }
    return math.max(1, count).toDouble();
  }

  static bool _isAsciiLetter(String c) {
    final v = c.codeUnitAt(0);
    return (v >= 65 && v <= 90) || (v >= 97 && v <= 122);
  }

  static String _foldDiacritics(String s) {
    const from = 'àáâãäåāăąçćčďèéêëēėęěìíîïīįñńňòóôõöøōőùúûüūůűýÿžšśşțţ';
    const to =   'aaaaaaaacccdeeeeeeeiiiiiinnnoooooooouuuuuuyyzssstt';
    final f = _chars(from);
    final t = _chars(to);
    final map = <String, String>{for (var i = 0; i < f.length && i < t.length; i++) f[i]: t[i]};
    final out = StringBuffer();
    for (final c in _chars(s)) {
      out.write(map[c] ?? c);
    }
    return out.toString();
  }
}

class WordToken {
  const WordToken({required this.text, required this.weight, required this.pause});
  final String text;
  final double weight;
  final double pause;
}

/// Snaps estimated word starts to detected vocal onsets with a small dynamic program.
/// Port of LyricScreen's Swift `OnsetRefiner`; mobile uses it when an onset list is supplied.
class OnsetRefiner {
  OnsetRefiner({
    this.sigma = 0.15,
    this.maxShift = 0.5,
    this.skipCost = 4.0,
    this.minWord = 0.10,
  });

  final double sigma;
  final double maxShift;
  final double skipCost;
  final double minWord;

  LyricLine refine(LyricLine line, List<double> allOnsets) {
    if (line.timing != LineTiming.estimated || line.words.length <= 1) return line;
    final onsets = allOnsets
        .where((o) => o >= line.start - maxShift && o < line.end)
        .toList();
    if (onsets.isEmpty) return line;
    final n = line.words.length;
    final m = onsets.length;
    final est = line.words.map((w) => w.start).toList();
    final best = List.generate(n + 1, (_) => List<double>.filled(m + 1, double.infinity));
    final fromJ = List.generate(n + 1, (_) => List<int>.filled(m + 1, -1));
    final chosen = List.generate(n + 1, (_) => List<int>.filled(m + 1, -1));
    best[0][0] = 0;
    for (var i = 0; i < n; i++) {
      for (var j = 0; j <= m; j++) {
        if (best[i][j] == double.infinity) continue;
        if (j == 0 || est[i] >= onsets[j - 1] + minWord) {
          final c = best[i][j] + skipCost;
          if (c < best[i + 1][j]) {
            best[i + 1][j] = c;
            fromJ[i + 1][j] = j;
            chosen[i + 1][j] = -1;
          }
        }
        for (var k = j; k < m; k++) {
          if (j > 0 && onsets[k] < onsets[j - 1] + minWord) continue;
          final d = (onsets[k] - est[i]).abs();
          if (d > maxShift) {
            if (onsets[k] > est[i]) break;
            continue;
          }
          final c = best[i][j] + (d / sigma) * (d / sigma);
          if (c < best[i + 1][k + 1]) {
            best[i + 1][k + 1] = c;
            fromJ[i + 1][k + 1] = j;
            chosen[i + 1][k + 1] = k;
          }
        }
      }
    }
    var finalJ = 0;
    var finalBest = double.infinity;
    for (var j = 0; j <= m; j++) {
      if (best[n][j] < finalBest) {
        finalBest = best[n][j];
        finalJ = j;
      }
    }
    if (finalBest == double.infinity) return line;
    final snapped = List<double?>.filled(n, null);
    var j = finalJ;
    for (var i = n; i > 0; i--) {
      final k = chosen[i][j];
      if (k >= 0) snapped[i - 1] = onsets[k];
      j = fromJ[i][j];
    }
    final starts = est.toList();
    final anchors = <(int, double)>[(-1, line.start - 0.0001)];
    for (var i = 0; i < n; i++) {
      if (snapped[i] != null) {
        starts[i] = snapped[i]!;
        anchors.add((i, snapped[i]!));
      }
    }
    anchors.add((n, line.words[n - 1].end));
    for (var a = 0; a < anchors.length - 1; a++) {
      final (i0, t0) = anchors[a];
      final (i1, t1) = anchors[a + 1];
      if (i1 - i0 <= 1) continue;
      final e0 = i0 >= 0 ? est[i0] : line.start;
      final e1 = i1 < n ? est[i1] : line.words[n - 1].end;
      for (var i = i0 + 1; i < i1; i++) {
        final f = e1 > e0 ? (est[i] - e0) / (e1 - e0) : (i - i0) / (i1 - i0);
        final start = i0 >= 0 ? t0 : line.start;
        starts[i] = start + f * (t1 - start);
      }
    }
    final words = <LyricWord>[];
    for (var i = 0; i < n; i++) {
      final end = i + 1 < n
          ? math.max(starts[i] + minWord, starts[i + 1])
          : math.max(line.words[i].end, starts[i] + minWord);
      words.add(LyricWord(text: line.words[i].text, start: starts[i], end: end));
    }
    return line.copyWith(words: words, timing: LineTiming.refined);
  }
}

/// Distributes plain/unsynced lyrics evenly across a song's duration so every visual style plays
/// instead of falling back to static text. Matches macOS `LiveStage.fallbackEstimatedLines`.
extension EstimatedLyricsPlayback on Lyrics {
  Lyrics estimatedForPlayback({double? songDuration}) {
    if (!isUnsynced || lines.isEmpty || lines.any((l) => l.words.isNotEmpty)) {
      return this;
    }
    final cleanTexts = lines
        .map((l) => l.text.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' '))
        .where((s) => s.isNotEmpty)
        .toList();
    if (cleanTexts.isEmpty) return this;

    final maxExplicit = lines.fold<double>(0.0, (m, l) => math.max(m, l.end));
    final fallback = math.max(24.0, cleanTexts.length * 3.6);
    final rawDur = (songDuration != null && songDuration.isFinite && songDuration > 0)
        ? songDuration
        : (estimatedDuration != null && estimatedDuration!.isFinite && estimatedDuration! > 0
            ? estimatedDuration!
            : (maxExplicit > 0 ? maxExplicit : fallback));
    final duration = math.max(4.0, rawDur);
    final intro = math.min(5.0, duration * 0.035);
    final finish = duration - math.min(3.0, duration * 0.02);
    final span = math.max(1.0, finish - intro);
    final step = span / cleanTexts.length;
    final estimator = WordTimingEstimator();
    final estimated = <LyricLine>[];
    for (var idx = 0; idx < cleanTexts.length; idx++) {
      final lineText = cleanTexts[idx];
      final start = intro + step * idx;
      final end = idx + 1 < cleanTexts.length ? intro + step * (idx + 1) : finish;
      final rawTokens = WordTimingEstimator.tokenize(lineText);
      final tokens = rawTokens.isEmpty
          ? [WordToken(text: lineText, weight: 1.0, pause: 0.0)]
          : rawTokens;
      final words = estimator.distribute(
        tokens,
        from: start,
        to: end,
        cap: double.infinity,
        fraction: 0.97,
        lastBonus: 1.5,
      );
      estimated.add(LyricLine(
        start: start,
        end: end,
        text: lineText,
        words: words,
        timing: LineTiming.estimated,
      ));
    }
    return Lyrics(lines: estimated, source: source, estimatedDuration: duration);
  }
}
