/// Shared data model for LyricScreen mobile.
library;

import 'dart:math' as math;

enum LineTiming { source, estimated, refined }

/// How precisely the lyrics are timed, for the status checklist.
enum LyricTiming { word, line, none }

class LyricWord {
  const LyricWord({required this.text, required this.start, required this.end});

  /// Keeps trailing spaces so the words of a line concatenate back to the line.
  final String text;
  final double start;
  final double end;

  String get display => text.trim();

  /// 0 before the word starts, 1 once it has been sung.
  double progressAt(double time) {
    if (!(end > start)) return time >= start ? 1 : 0;
    return ((time - start) / (end - start)).clamp(0.0, 1.0);
  }

  LyricWord copyWith({double? start, double? end}) =>
      LyricWord(text: text, start: start ?? this.start, end: end ?? this.end);
}

class LyricLine {
  const LyricLine({
    required this.start,
    required this.end,
    required this.text,
    required this.words,
    required this.timing,
  });

  final double start;

  /// When the line stops being current: the next line's start.
  final double end;
  final String text;
  final List<LyricWord> words;
  final LineTiming timing;

  bool get isBreak => words.isEmpty;
  String get displayText => text.trim();

  LyricLine copyWith({double? start, double? end, String? text, List<LyricWord>? words, LineTiming? timing}) =>
      LyricLine(
        start: start ?? this.start,
        end: end ?? this.end,
        text: text ?? this.text,
        words: words ?? this.words,
        timing: timing ?? this.timing,
      );
}

/// Timed text before word timing is resolved: from LRC or from a Lyricsfile.
class TimedLine {
  TimedLine({
    required this.start,
    this.end,
    required this.text,
    List<LyricWord>? words,
  }) : words = words ?? [];

  double start;
  double? end;
  String text;
  List<LyricWord> words;
}

class Lyrics {
  const Lyrics({required this.lines, this.source = '', this.estimatedDuration});

  static const Lyrics empty = Lyrics(lines: []);

  final List<LyricLine> lines;
  final String source;
  final double? estimatedDuration;

  bool get isEmpty => lines.isEmpty;
  bool get isInstrumental => source == 'Instrumental';

  bool get hasSourceWordTiming => lines.any((l) => l.timing == LineTiming.source && l.words.isNotEmpty);

  LyricTiming get timing {
    if (lines.every((l) => l.isBreak)) return LyricTiming.none;
    return hasSourceWordTiming ? LyricTiming.word : LyricTiming.line;
  }

  bool get isUnsynced => source.contains('unsynced');

  /// Index of the line current at [t], or null before the first line.
  int? lineIndexAt(double t) {
    var lo = 0;
    var hi = lines.length - 1;
    int? found;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].start <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }
}

class TrackInfo {
  const TrackInfo({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    this.artworkUrl,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final double duration;
  final String? artworkUrl;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'duration': duration,
        if (artworkUrl != null) 'artworkUrl': artworkUrl,
      };

  factory TrackInfo.fromJson(Map<String, dynamic> json) => TrackInfo(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String? ?? '',
        album: json['album'] as String? ?? '',
        duration: (json['duration'] as num?)?.toDouble() ?? 0,
        artworkUrl: json['artworkUrl'] as String?,
      );
}

/// sRGB colour with straight alpha, kept independent of Flutter so pure tests need no widgets.
class RGBA {
  const RGBA(this.r, this.g, this.b, [this.a = 1.0]);

  final double r;
  final double g;
  final double b;
  final double a;

  static const white = RGBA(1, 1, 1);
  static const black = RGBA(0, 0, 0);

  RGBA withAlpha(double alpha) => RGBA(r, g, b, alpha);

  RGBA mix(RGBA other, double t) => RGBA(
        r + (other.r - r) * t,
        g + (other.g - g) * t,
        b + (other.b - b) * t,
        a + (other.a - a) * t,
      );

  int get argb => ((a.clamp(0, 1) * 255).round() << 24) |
      ((r.clamp(0, 1) * 255).round() << 16) |
      ((g.clamp(0, 1) * 255).round() << 8) |
      (b.clamp(0, 1) * 255).round();

  String get hex {
    String h(double x) => (x.clamp(0, 1) * 255).round().toRadixString(16).padLeft(2, '0');
    return '#${h(r)}${h(g)}${h(b)}'.toUpperCase();
  }
}

/// Converts [0, 1] linear light to gamma-encoded sRGB and back.
double srgbToLinear(double x) {
  final v = x.clamp(0.0, 1.0);
  return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double linearToSrgb(double x) {
  final v = x.clamp(0.0, 1.0);
  return v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1 / 2.4).toDouble() - 0.055;
}
