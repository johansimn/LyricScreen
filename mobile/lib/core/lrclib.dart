import 'dart:convert';
import 'dart:io';

import 'lrc.dart';
import 'models.dart';
import 'word_timing.dart';

class ApiResponse {
  const ApiResponse(this.statusCode, this.body);
  final int statusCode;
  final String? body;
}

/// HTTP boundary for LRCLIB; tests inject a deterministic fake.
abstract class LyricsApi {
  Future<ApiResponse> get(Uri uri);
}

class HttpLyricsApi implements LyricsApi {
  HttpLyricsApi({HttpClient? client}) : _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 8));

  final HttpClient _client;

  @override
  Future<ApiResponse> get(Uri uri) async {
    final request = await _client.getUrl(uri).timeout(const Duration(seconds: 10));
    request.headers.set(HttpHeaders.userAgentHeader, 'LyricScreen/1.0 mobile (https://github.com/johansimn)');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(const Duration(seconds: 15));
    final body = await utf8.decoder.bind(response).join();
    return ApiResponse(response.statusCode, body);
  }
}

class LyricsApiException implements Exception {
  const LyricsApiException(this.message);
  final String message;
  @override
  String toString() => 'LyricsApiException: $message';
}

/// One LRCLIB record. Mirrors the fields LyricScreen's Swift client decodes.
class LrclibRecord {
  LrclibRecord({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    required this.duration,
    required this.instrumental,
    required this.hasWordSync,
    required this.syncedLyrics,
    required this.plainLyrics,
    required this.lyricsfile,
    this.incomplete = false,
  });

  final int id;
  final String trackName;
  final String artistName;
  final String? albumName;
  final double? duration;
  final bool instrumental;
  final bool? hasWordSync;
  final String? syncedLyrics;
  final String? plainLyrics;
  final String? lyricsfile;
  final bool incomplete;

  int get timing {
    if (hasWordSync == true && (lyricsfile?.isNotEmpty ?? false)) return 2;
    return (syncedLyrics?.isNotEmpty ?? false) ? 1 : 0;
  }

  bool get hasText => timing > 0 || (plainLyrics?.isNotEmpty ?? false);

  List<TimedLine> get timedLines {
    if (timing == 2 && lyricsfile != null) return LyricsfileParser.parse(lyricsfile!).lines;
    final lrc = syncedLyrics;
    if (lrc == null || lrc.isEmpty) return const [];
    return LrcParser.parse(lrc).lines;
  }

  factory LrclibRecord.fromJson(Map<String, dynamic> json) => LrclibRecord(
        id: (json['id'] as num?)?.toInt() ?? 0,
        trackName: json['trackName'] as String? ?? '',
        artistName: json['artistName'] as String? ?? '',
        albumName: json['albumName'] as String?,
        duration: (json['duration'] as num?)?.toDouble(),
        instrumental: json['instrumental'] as bool? ?? false,
        hasWordSync: json['hasWordSync'] as bool?,
        syncedLyrics: json['syncedLyrics'] as String?,
        plainLyrics: json['plainLyrics'] as String?,
        lyricsfile: json['lyricsfile'] as String?,
      );

  LrclibRecord markedIncomplete(bool value) => LrclibRecord(
        id: id,
        trackName: trackName,
        artistName: artistName,
        albumName: albumName,
        duration: duration,
        instrumental: instrumental,
        hasWordSync: hasWordSync,
        syncedLyrics: syncedLyrics,
        plainLyrics: plainLyrics,
        lyricsfile: lyricsfile,
        incomplete: value,
      );
}

/// Finds the best lyric record for the recording reported by the player.
class LRCLIBClient {
  LRCLIBClient({LyricsApi? api}) : api = api ?? HttpLyricsApi();

  static final Uri base = Uri.parse('https://lrclib.net');
  final LyricsApi api;

  Future<LrclibRecord?> lookup(TrackInfo track, {bool retry = false}) async {
    final match = _RecordingMatch(track);
    final pool = <int, LrclibRecord>{};
    int? exactId;
    Object? failure;

    if (track.duration.isFinite && track.duration > 0 && track.duration < 86400) {
      final signature = <String, String>{
        'track_name': track.title,
        'artist_name': track.artist,
        'duration': track.duration.round().toString(),
        if (track.album.isNotEmpty) 'album_name': track.album,
      };
      try {
        final exact = await _getRecord('/api/get', signature);
        if (exact != null) {
          if (exact.instrumental) return exact;
          pool[exact.id] = exact;
          exactId = exact.id;
          if (exact.timing == 2) return exact;
        }
      } catch (e) {
        failure = e;
      }
    }

    final queries = _searchQueries(track.artist, track.title);
    for (var index = 0; index < queries.length; index++) {
      try {
        final records = await _search('/api/search', queries[index]);
        for (final record in records) {
          pool.putIfAbsent(record.id, () => record);
        }
      } catch (e) {
        failure = e;
        break;
      }
      final best = _choose(pool, exactId, match);
      if (best != null && best.record.timing == 2 && best.tier <= 1) break;
      if (index >= 1 && best != null && best.record.timing > 0) break;
    }

    final best = _choose(pool, exactId, match);
    if (best != null) {
      return failure == null || (best.record.timing == 2 && best.tier <= 1)
          ? best.record
          : best.record.markedIncomplete(true);
    }
    if (failure != null) throw failure;
    return null;
  }

  /// Free-text search for the Search screen. Keeps records with words or instrumentals.
  Future<List<LrclibRecord>> search(String query, {int limit = 25}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final records = await _search('/api/search', {'q': q});
    return records.where((r) => r.hasText || r.instrumental).take(limit).toList();
  }

  ({LrclibRecord record, int tier})? _choose(
      Map<int, LrclibRecord> pool, int? exactId, _RecordingMatch match) {
    final candidates = pool.values.where((r) => r.hasText && !r.instrumental).toList();
    if (candidates.isEmpty) return null;
    final durations = candidates
        .map((r) => r.duration)
        .whereType<double>()
        .where((d) => d > 0)
        .toList();
    int support(double? d) {
      if (d == null || d <= 0) return 0;
      return durations.where((x) => (x - d).abs() <= 1.5).length;
    }

    ({LrclibRecord record, int tier})? best;
    List<num>? bestKey;
    for (final candidate in candidates) {
      final identity = match.identity(candidate.trackName, candidate.artistName);
      final isExact = candidate.id == exactId;
      if (identity == null && !isExact) continue;
      final gap = candidate.duration != null && candidate.duration! > 0
          ? (candidate.duration! - match.duration).abs()
          : double.infinity;
      final tier = isExact && identity == null
          ? 0
          : !gap.isFinite
              ? (match.sameAlbum(candidate.albumName) ? 1 : 3)
              : gap <= 2.5
                  ? 0
                  : gap <= 10
                      ? 1
                      : (gap <= 45 && match.sameAlbum(candidate.albumName))
                          ? 2
                          : 3;
      final versionMismatch = match.versionMismatch(candidate.trackName, candidate.albumName);
      if (tier == 3 && !(match.sameAlbum(candidate.albumName) || gap <= (20 > match.duration * 0.20 ? 20 : match.duration * 0.20))) {
        continue;
      }
      var record = candidate;
      if (tier == 3) {
        // Text-only fallback: keep the words, drop timestamps that cannot be trusted.
        record = LrclibRecord(
          id: candidate.id,
          trackName: candidate.trackName,
          artistName: candidate.artistName,
          albumName: candidate.albumName,
          duration: candidate.duration,
          instrumental: false,
          hasWordSync: false,
          syncedLyrics: null,
          plainLyrics: candidate.plainLyrics?.isNotEmpty == true
              ? candidate.plainLyrics
              : candidate.timedLines.map((l) => l.text).where((t) => t.isNotEmpty).join('\n'),
          lyricsfile: null,
          incomplete: candidate.incomplete,
        );
      }
      final key = <num>[
        record.timing > 0 ? 0 : 1,
        tier <= 1 ? 0 : (tier == 2 ? 1 : 2),
        versionMismatch ? 1 : 0,
        -record.timing,
        (identity?.artistPenalty ?? 0),
        tier,
        isExact ? 0 : 1,
        -(support(candidate.duration).clamp(0, 6)),
        gap.isFinite ? gap : 1000,
        record.id,
      ];
      if (bestKey == null || _lexLess(key, bestKey)) {
        bestKey = key;
        best = (record: record, tier: tier);
      }
    }
    return best;
  }

  static bool _lexLess(List<num> a, List<num> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      final c = a[i].compareTo(b[i]);
      if (c != 0) return c < 0;
    }
    return a.length < b.length;
  }

  static List<Map<String, String>> _searchQueries(String artist, String title) {
    final core = _titleVariants(title).last;
    final primary = _primaryArtist(artist);
    final queries = <Map<String, String>>[
      {'track_name': core, 'artist_name': artist},
      {'q': '$core $primary'},
    ];
    if (primary != artist) queries.add({'track_name': core, 'artist_name': primary});
    final plain = _bareTitle(title);
    if (plain.isNotEmpty && plain != core) {
      queries.add({'track_name': plain, 'artist_name': primary});
    }
    final seen = <String>{};
    return queries.where((q) {
      final key = q.entries.map((e) => '${e.key}=${e.value.toLowerCase()}').join('&');
      return seen.add(key);
    }).toList();
  }

  Uri _uri(String path, Map<String, String> query) {
    return base.replace(path: path, queryParameters: query.isEmpty ? null : query);
  }

  Future<LrclibRecord?> _getRecord(String path, Map<String, String> query) async {
    final response = await api.get(_uri(path, query));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      if (response.statusCode == 429 || response.statusCode == 503) {
        throw const LyricsApiException('LRCLIB is rate limiting or unavailable');
      }
      throw LyricsApiException('LRCLIB returned ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body ?? '');
    if (decoded is! Map<String, dynamic>) {
      throw const LyricsApiException('LRCLIB returned an invalid record');
    }
    return LrclibRecord.fromJson(decoded);
  }

  Future<List<LrclibRecord>> _search(String path, Map<String, String> query) async {
    final response = await api.get(_uri(path, query));
    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) throw LyricsApiException('LRCLIB returned ${response.statusCode}');
    final decoded = jsonDecode(response.body ?? '');
    if (decoded is! List) throw const LyricsApiException('LRCLIB returned an invalid search result');
    final records = <LrclibRecord>[];
    for (final item in decoded) {
      if (item is Map<String, dynamic>) {
        try {
          records.add(LrclibRecord.fromJson(item));
        } catch (_) {
          // A bad row should not discard the other results.
        }
      }
    }
    return records;
  }

  // MARK: Matching (shared rules with the Swift client, compacted for mobile)

  static String _matchKey(String value) {
    final lower = _fold(value.toLowerCase());
    final out = StringBuffer();
    for (final rune in lower.runes) {
      final ch = String.fromCharCode(rune);
      if (RegExp(r'[a-z0-9]').hasMatch(ch)) out.write(ch);
    }
    return out.toString();
  }

  static String _fold(String s) {
    const from = 'àáâãäåāăąçćčďèéêëēėęěìíîïīįñńňòóôõöøōőùúûüūůűýÿžšśşțţ';
    const to = 'aaaaaaaacccdeeeeeeeiiiiiinnnoooooooouuuuuuyyzssstt';
    final f = from.split('');
    final t = to.split('');
    final map = <String, String>{for (var i = 0; i < f.length && i < t.length; i++) f[i]: t[i]};
    final out = StringBuffer();
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      out.write(map[ch] ?? ch);
    }
    return out.toString();
  }

  static String _bareTitle(String title) {
    var rest = title.replaceAll('&amp;', '&').replaceAll('&#39;', "'").replaceAll('&quot;', '"');
    final dash = rest.indexOf(' - ');
    if (dash >= 0) rest = rest.substring(0, dash);
    rest = rest.replaceAll(RegExp(r'\([^()]*\)?|\[[^\[\]]*\]?'), ' ');
    return rest.trim();
  }

  static List<String> _titleVariants(String title) {
    var core = title.replaceAll('&amp;', '&').replaceAll('&#39;', "'").replaceAll('&quot;', '"');
    core = core.replaceAll(
        RegExp(r'\s+-\s+(?:\d{4}\s+)?(?:(?:digital(?:ly)?\s+)?remaster(?:ed)?(?:\s+version)?(?:\s+\d{4})?|single version|album version|mono|stereo|bonus track)\s*$',
            caseSensitive: false),
        '');
    core = core.replaceAll(RegExp(r'(?:\s+-\s+explicit(?:\s+version)?|\s*[\(\[]explicit(?:\s+version)?[\)\]])\s*$', caseSensitive: false), '');
    core = core.replaceAll(RegExp(r'\s*[\(\[](?:feat\.?|ft\.?|featuring|with)\s+[^\)\]]+[\)\]]', caseSensitive: false), '');
    core = core.trim();
    return core.isEmpty || core == title ? [title] : [title, core];
  }

  static String _primaryArtist(String artist) {
    final match = RegExp(r'\s*(?:,|;|&|\s+x\s+|\s+/\s+|\s+(?:feat\.?|ft\.?|featuring)\s+)\s*', caseSensitive: false)
        .firstMatch(artist);
    return match == null ? artist : artist.substring(0, match.start).trim();
  }
}

class _RecordingMatch {
  _RecordingMatch(this.track)
      : title = _norm(track.title),
        titleBase = _norm(LRCLIBClient._bareTitle(track.title)),
        artistNames = _artistNames(track.artist),
        album = _norm(track.album),
        duration = track.duration;

  final TrackInfo track;
  final String title;
  final String titleBase;
  final Set<String> artistNames;
  final String album;
  final double duration;

  static String _norm(String s) => LRCLIBClient._matchKey(s);

  static Set<String> _artistNames(String artist) {
    final parts = artist
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s*(?:,|;|&|\s+x\s+|\s+/\s+|\s+(?:feat\.?|ft\.?|featuring|with)\s+)\s*', caseSensitive: false), '\u001f')
        .split('\u001f')
        .map(_norm)
        .where((p) => p.isNotEmpty)
        .toSet();
    return parts;
  }

  String get _primary => artistNames.isEmpty ? '' : artistNames.first;

  bool sameAlbum(String? other) => album.isNotEmpty && album == _norm(other ?? '');

  ({int artistPenalty, bool titleExact})? identity(String otherTitle, String otherArtist) {
    final artist = _artistNames(otherArtist);
    if (titleBase.isEmpty || artistNames.isEmpty || artist.isEmpty) return null;
    var artistPenalty = 0;
    final sameArtist = artistNames.length == artist.length && artistNames.containsAll(artist);
    if (!sameArtist) {
      if (artist.contains(_primary) || artistNames.contains(artist.first)) {
        artistPenalty = 1;
      } else {
        return null;
      }
    }
    final otherBase = _norm(LRCLIBClient._bareTitle(otherTitle));
    final otherTitleNorm = _norm(otherTitle);
    if (titleBase != otherBase && title != otherTitleNorm) return null;
    return (artistPenalty: artistPenalty, titleExact: title == otherTitleNorm);
  }

  bool versionMismatch(String otherTitle, String? otherAlbum) {
    final hay = '${otherTitle.toLowerCase()} ${(otherAlbum ?? '').toLowerCase()}';
    final mine = '${track.title.toLowerCase()} ${track.album.toLowerCase()}';
    const tags = ['live', 'remix', 'acoustic', 'sped up', 'slowed', 'reverb', 'instrumental', 'karaoke', 'demo', 'cover'];
    for (final tag in tags) {
      final inTheirs = hay.contains(tag);
      final inMine = mine.contains(tag);
      if (inTheirs && !inMine) return true;
    }
    return false;
  }
}

/// Lyrics for a track: LRCLIB word/line sync with estimated word timings, cached in memory and on disk.
class LyricsProvider {
  LyricsProvider({
    LyricsApi? api,
    String? cachePath,
    DateTime Function()? clock,
    WordTimingEstimator? estimator,
  })  : _api = api ?? HttpLyricsApi(),
        _clock = clock ?? DateTime.now,
        _estimator = estimator ?? WordTimingEstimator(),
        _cacheDir = Directory(cachePath ?? '${Directory.systemTemp.path}/lyricscreen_mobile_cache') {
    try {
      _cacheDir.createSync(recursive: true);
    } catch (_) {}
  }

  final LyricsApi _api;
  final DateTime Function() _clock;
  final WordTimingEstimator _estimator;
  final Directory _cacheDir;
  final Map<String, Lyrics> _memory = {};
  late final LRCLIBClient _client = LRCLIBClient(api: _api);

  static const int lookupVersion = 4;

  Future<Lyrics> lyricsFor(TrackInfo track, {bool retry = false}) async {
    final key = _cacheKey(track);
    if (!retry && _memory.containsKey(key)) return _memory[key]!;
    final stored = _readDisk(key);
    final previous = stored == null ? null : _build(stored, track);
    if (!retry && stored != null && previous != null) {
      final current = (stored['lookupVersion'] as int?) == lookupVersion;
      final hasTimed = previous.timing != LyricTiming.none;
      final incomplete = stored['incomplete'] == true;
      if (stored['instrumental'] == true || (hasTimed && !incomplete && current)) {
        _memory[key] = previous;
        return previous;
      }
      final age = _clock().millisecondsSinceEpoch - (stored['fetched'] as int? ?? 0);
      if (current && age < _ttlMs(stored, previous) * 1000) return previous;
    }

    try {
      final record = await _client.lookup(track, retry: retry);
      final updated = <String, dynamic>{
        'fetched': _clock().millisecondsSinceEpoch,
        'hasWordSync': record?.hasWordSync,
        'instrumental': record?.instrumental ?? false,
        'duration': record?.duration ?? track.duration,
        'syncedLyrics': record?.syncedLyrics,
        'plainLyrics': record?.plainLyrics,
        'lyricsfile': record?.lyricsfile,
        'lookupVersion': lookupVersion,
        if (record?.incomplete == true) 'incomplete': true,
      };
      var lyrics = _build(updated, track);
      if (lyrics.isEmpty && updated['instrumental'] != true) {
        final earlier = stored != null &&
                stored['lookupVersion'] == lookupVersion &&
                stored['syncedLyrics'] == null &&
                stored['lyricsfile'] == null &&
                stored['plainLyrics'] == null &&
                stored['instrumental'] != true
            ? (stored['misses'] as int? ?? 1)
            : 0;
        updated['misses'] = earlier + 1;
      }
      if (updated['instrumental'] != true &&
          stored != null &&
          previous != null &&
          !previous.isEmpty &&
          (lyrics.isEmpty || (updated['incomplete'] == true && lyrics.timing == LyricTiming.none && previous.timing != LyricTiming.none))) {
        final restored = Map<String, dynamic>.from(stored);
        restored['fetched'] = _clock().millisecondsSinceEpoch;
        restored['lookupVersion'] = lookupVersion;
        if (updated['incomplete'] == true) {
          restored['incomplete'] = true;
        } else {
          restored.remove('incomplete');
        }
        restored.remove('misses');
        _writeDisk(key, restored);
        lyrics = previous;
        if (restored['incomplete'] != true) _memory[key] = lyrics;
        return lyrics;
      }
      _writeDisk(key, updated);
      if (updated['incomplete'] != true && (updated['instrumental'] == true || lyrics.timing != LyricTiming.none)) {
        _memory[key] = lyrics;
      }
      return lyrics;
    } catch (e) {
      if (previous != null && !previous.isEmpty) return previous;
      rethrow;
    }
  }

  /// Builds and caches lyrics from an already-fetched search result without another request.
  Lyrics lyricsFromRecord(LrclibRecord record, TrackInfo track) {
    final updated = <String, dynamic>{
      'fetched': _clock().millisecondsSinceEpoch,
      'hasWordSync': record.hasWordSync,
      'instrumental': record.instrumental,
      'duration': record.duration ?? track.duration,
      'syncedLyrics': record.syncedLyrics,
      'plainLyrics': record.plainLyrics,
      'lyricsfile': record.lyricsfile,
      'lookupVersion': lookupVersion,
    };
    final lyrics = _build(updated, track);
    final key = _cacheKey(track);
    _writeDisk(key, updated);
    if (updated['instrumental'] == true || lyrics.timing != LyricTiming.none) {
      _memory[key] = lyrics;
    }
    return lyrics;
  }

  Future<List<LrclibRecord>> searchTracks(String query, {int limit = 25}) =>
      _client.search(query, limit: limit);

  Lyrics _build(Map<String, dynamic> s, TrackInfo track) {
    if (s['instrumental'] == true) return const Lyrics(lines: [], source: 'Instrumental');
    final storedDuration = (s['duration'] as num?)?.toDouble() ?? 0;
    final duration = storedDuration > 0 ? storedDuration : (track.duration > 0 ? track.duration : null);
    Lyrics resolve(List<TimedLine> lines) {
      final out = _estimator.resolve(lines, duration: duration);
      return Lyrics(lines: out.lines, source: out.source);
    }

    if (s['hasWordSync'] == true && s['lyricsfile'] is String) {
      final lines = LyricsfileParser.parse(s['lyricsfile'] as String).lines;
      if (lines.any((l) => l.words.isNotEmpty)) {
        final resolved = resolve(lines);
        return Lyrics(lines: resolved.lines, source: 'LRCLIB');
      }
    }
    if (s['syncedLyrics'] is String && (s['syncedLyrics'] as String).isNotEmpty) {
      final resolved = resolve(LrcParser.parse(s['syncedLyrics'] as String).lines);
      if (resolved.timing != LyricTiming.none) {
        return Lyrics(lines: resolved.lines, source: 'LRCLIB');
      }
    }
    if (s['plainLyrics'] is String && (s['plainLyrics'] as String).isNotEmpty) {
      final lines = (s['plainLyrics'] as String)
          .split(RegExp(r'\r\n|\n|\r'))
          .map((text) => LyricLine(start: 0, end: 0, text: text, words: const [], timing: LineTiming.source))
          .toList();
      return Lyrics(lines: lines, source: 'LRCLIB (unsynced)', estimatedDuration: duration);
    }
    return Lyrics.empty;
  }

  static int _ttlMs(Map<String, dynamic> stored, Lyrics lyrics) {
    if (stored['incomplete'] == true) return 300;
    if (lyrics.lines.isNotEmpty) return 21600;
    switch (stored['misses'] as int? ?? 1) {
      case <= 1:
        return 1200;
      case 2:
        return 3600;
      case 3:
        return 10800;
      default:
        return 21600;
    }
  }

  String _cacheKey(TrackInfo track) {
    final raw = '${track.id}\n${track.artist}\n${track.title}\n${track.album}\n${track.duration}';
    var hash1 = 0x811c9dc5;
    var hash2 = 0x01000193;
    for (final unit in raw.codeUnits) {
      hash1 = ((hash1 ^ unit) * 0x01000193) & 0xffffffff;
      hash2 = ((hash2 + unit) * 0x85ebca6b) & 0xffffffff;
    }
    String h(int v) => v.toRadixString(16).padLeft(8, '0');
    return 'track-${h(hash1)}${h(hash2)}';
  }

  Map<String, dynamic>? _readDisk(String key) {
    try {
      final file = File('${_cacheDir.path}/$key.json');
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  void _writeDisk(String key, Map<String, dynamic> value) {
    try {
      final file = File('${_cacheDir.path}/$key.json');
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(jsonEncode(value), flush: true);
      temp.renameSync(file.path);
    } catch (_) {}
  }
}
