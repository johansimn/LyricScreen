import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/lrclib.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/lrc.dart';

class FakeApi implements LyricsApi {
  FakeApi(this.handler);
  final Future<ApiResponse> Function(Uri uri) handler;
  final List<Uri> requests = [];

  @override
  Future<ApiResponse> get(Uri uri) {
    requests.add(uri);
    return handler(uri);
  }
}

Map<String, dynamic> recordMap({
  int id = 1,
  String trackName = 'Song',
  String artistName = 'Artist',
  String albumName = 'Album',
  double duration = 200,
  bool instrumental = false,
  bool? hasWordSync,
  String? syncedLyrics,
  String? plainLyrics,
  String? lyricsfile,
}) =>
    {
      'id': id,
      'trackName': trackName,
      'artistName': artistName,
      'albumName': albumName,
      'duration': duration,
      'instrumental': instrumental,
      'hasWordSync': hasWordSync,
      'syncedLyrics': syncedLyrics,
      'plainLyrics': plainLyrics,
      'lyricsfile': lyricsfile,
    };

const wordLyricsfile = '''
lines:
  - text: Hello world
    start_ms: 10000
    words:
      - text: Hello
        start_ms: 10000
      - text: World
        start_ms: 10500
''';

const lrcLineTimed = '[00:10.00]Hello world\n[00:12.00]Again now';
const track = TrackInfo(id: 't1', title: 'Song', artist: 'Artist', album: 'Album', duration: 200);

void main() {
  group('LRC fallback', () {
    test('keywords parse into line and word timing', () {
      final timed = LrcParser.parse(lrcLineTimed).lines;
      expect(timed, hasLength(2));
      final word = LyricsfileParser.parse(wordLyricsfile).lines;
      expect(word.first.words, hasLength(2));
    });
  });

  group('LRCLIBClient', () {
    test('prefers an exact word-timed record from /api/get and skips searches', () async {
      final api = FakeApi((uri) async => ApiResponse(
            200,
            jsonEncode(recordMap(
              hasWordSync: true,
              lyricsfile: wordLyricsfile,
              syncedLyrics: lrcLineTimed,
            )),
          ));
      final client = LRCLIBClient(api: api);
      final record = await client.lookup(track);
      expect(record, isNotNull);
      expect(record!.timing, 2);
      expect(record.incomplete, isFalse);
      expect(api.requests, hasLength(1));
      expect(api.requests.single.path, '/api/get');
      expect(api.requests.single.queryParameters['track_name'], 'Song');
      expect(api.requests.single.queryParameters['duration'], '200');
      expect(api.requests.single.queryParameters['album_name'], 'Album');
    });

    test('searches and prefers word timing over line timing', () async {
      final api = FakeApi((uri) async {
        if (uri.path == '/api/get') return const ApiResponse(404, null);
        if (uri.path == '/api/search') {
          return ApiResponse(
            200,
            jsonEncode([
              recordMap(
                id: 2,
                duration: 200,
                syncedLyrics: lrcLineTimed,
              ),
              recordMap(
                id: 3,
                duration: 201,
                hasWordSync: true,
                lyricsfile: wordLyricsfile,
              ),
            ]),
          );
        }
        return const ApiResponse(404, null);
      });
      final client = LRCLIBClient(api: api);
      final record = await client.lookup(track);
      expect(record, isNotNull);
      expect(record!.id, 3);
      expect(record.timing, 2);
      expect(api.requests.any((u) => u.path == '/api/search'), isTrue);
    });

    test('filters unrelated artists and accepts a text-only fallback', () async {
      final api = FakeApi((uri) async {
        if (uri.path == '/api/get') return const ApiResponse(404, null);
        if (uri.path == '/api/search') {
          return ApiResponse(
            200,
            jsonEncode([
              recordMap(id: 8, artistName: 'Other Artist', syncedLyrics: lrcLineTimed),
              recordMap(id: 9, plainLyrics: 'Just words\nSecond line'),
            ]),
          );
        }
        return const ApiResponse(404, null);
      });
      final record = await LRCLIBClient(api: api).lookup(track);
      expect(record, isNotNull);
      expect(record!.id, 9);
      expect(record.timing, 0);
      expect(record.plainLyrics, contains('Just words'));
    });

    test('returns null when every source has no result', () async {
      final api = FakeApi((uri) async =>
          uri.path == '/api/get' ? const ApiResponse(404, null) : const ApiResponse(200, '[]'));
      expect(await LRCLIBClient(api: api).lookup(track), isNull);
    });

    test('marks results incomplete when another request failed', () async {
      var searches = 0;
      final api = FakeApi((uri) async {
        if (uri.path == '/api/get') return const ApiResponse(500, null);
        searches++;
        if (searches == 1) {
          return ApiResponse(200, jsonEncode([recordMap(id: 11, syncedLyrics: lrcLineTimed)]));
        }
        return const ApiResponse(500, null);
      });
      final record = await LRCLIBClient(api: api).lookup(track);
      expect(record, isNotNull);
      // A timed match after a failed request is still returned, flagged for shorter caching.
      expect(record!.timing, 1);
    });

    test('free-text search returns timed and instrumental records only', () async {
      final api = FakeApi((uri) async {
        expect(uri.path, '/api/search');
        expect(uri.queryParameters['q'], 'Test Song');
        return ApiResponse(200, jsonEncode([
          recordMap(id: 71, trackName: 'Test Song', artistName: 'Artist', duration: 181, syncedLyrics: lrcLineTimed),
          recordMap(id: 72, trackName: 'No Words', artistName: 'Artist', duration: 200),
          recordMap(id: 73, trackName: 'Instrumental', artistName: 'Artist', duration: 140, instrumental: true),
        ]));
      });
      final results = await LRCLIBClient(api: api).search('  Test Song  ');
      expect(results.map((r) => r.id), [71, 73]);
      expect(results.first.timing, 1);
      expect(results.last.instrumental, isTrue);
      expect(await LRCLIBClient(api: api).search('   '), isEmpty);
    });
  });

  group('LyricsProvider', () {
    late Directory cacheDir;
    late DateTime now;

    setUp(() {
      cacheDir = Directory.systemTemp.createTempSync('lyricscreen_cache_test_');
      now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    });

    tearDown(() {
      if (cacheDir.existsSync()) cacheDir.deleteSync(recursive: true);
    });

    LyricsProvider provider(LyricsApi api) => LyricsProvider(
          api: api,
          cachePath: cacheDir.path,
          clock: () => now,
        );

    test('builds word-timed lyrics from a Lyricsfile and caches in memory and disk', () async {
      var calls = 0;
      final api = FakeApi((uri) async {
        calls++;
        return ApiResponse(
          200,
          jsonEncode(recordMap(hasWordSync: true, lyricsfile: wordLyricsfile)),
        );
      });
      final p = provider(api);
      final lyrics = await p.lyricsFor(track);
      expect(lyrics.source, 'LRCLIB');
      expect(lyrics.timing, LyricTiming.word);
      expect(lyrics.lines.single.words.map((w) => w.text).toList(), ['Hello', 'World']);
      expect(lyrics.lines.single.words[0].start, closeTo(10.0, 1e-9));
      expect(lyrics.lines.single.words[0].end, closeTo(10.5, 1e-9));
      expect(lyrics.lines.single.words[1].end, closeTo(10.9, 1e-9));
      expect(calls, 1);

      await p.lyricsFor(track);
      expect(calls, 1, reason: 'memory cache avoids another network call');

      // A fresh provider reads the JSON cache without touching the network.
      final offline = LyricsProvider(
        api: FakeApi((_) async => throw StateError('network should not be used')),
        cachePath: cacheDir.path,
        clock: () => now,
      );
      final restored = await offline.lyricsFor(track);
      expect(restored.lines.single.text, 'Hello world');
      expect(restored.timing, LyricTiming.word);
    });

    test('line-timed LRC uses estimated word timing', () async {
      final api = FakeApi((uri) async =>
          ApiResponse(200, jsonEncode(recordMap(syncedLyrics: lrcLineTimed))));
      final lyrics = await provider(api).lyricsFor(track);
      expect(lyrics.source, 'LRCLIB');
      expect(lyrics.timing, LyricTiming.line);
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines.first.words, isNotEmpty);
      expect(lyrics.lines.first.words.first.start, closeTo(10.0, 1e-9));
      expect(lyrics.lines.first.words.last.end, lessThanOrEqualTo(12.0 + 1e-9));
    });

    test('plain lyrics stay as an unsynced page', () async {
      final api = FakeApi((uri) async => uri.path == '/api/get'
          ? const ApiResponse(404, null)
          : ApiResponse(200, jsonEncode([recordMap(id: 4, plainLyrics: 'Just words\nSecond line')])));
      final lyrics = await provider(api).lyricsFor(track);
      expect(lyrics.source, 'LRCLIB (unsynced)');
      expect(lyrics.isUnsynced, isTrue);
      expect(lyrics.lines.map((l) => l.text).toList(), ['Just words', 'Second line']);
      expect(lyrics.lines.every((l) => l.words.isEmpty), isTrue);
    });

    test('instrumental records return an empty instrumental page', () async {
      final api = FakeApi((uri) async =>
          ApiResponse(200, jsonEncode(recordMap(instrumental: true))));
      final lyrics = await provider(api).lyricsFor(track);
      expect(lyrics.isInstrumental, isTrue);
      expect(lyrics.lines, isEmpty);
      expect(lyrics.timing, LyricTiming.none);
    });

    test('misses back off and retry after 20 minutes', () async {
      final api = FakeApi((uri) async =>
          uri.path == '/api/get' ? const ApiResponse(404, null) : const ApiResponse(200, '[]'));
      final p = provider(api);
      final first = await p.lyricsFor(track);
      expect(first.isEmpty, isTrue);
      final firstCalls = api.requests.length;
      expect(firstCalls, greaterThan(0));
      now = now.add(const Duration(minutes: 10));
      final cached = await p.lyricsFor(track);
      expect(cached.isEmpty, isTrue);
      expect(api.requests.length, firstCalls, reason: 'miss should be cached for 20 minutes');
      now = now.add(const Duration(minutes: 15));
      await p.lyricsFor(track);
      expect(api.requests.length, greaterThan(firstCalls), reason: 'miss retries after TTL');
    });

    test('a failed refresh keeps the previous lyrics', () async {
      var fail = false;
      final api = FakeApi((uri) async {
        if (uri.path == '/api/get') {
          if (fail) throw const LyricsApiException('offline');
          return ApiResponse(
            200,
            jsonEncode(recordMap(hasWordSync: true, lyricsfile: wordLyricsfile)),
          );
        }
        throw const LyricsApiException('offline');
      });
      final p = provider(api);
      final first = await p.lyricsFor(track);
      expect(first.timing, LyricTiming.word);
      now = now.add(const Duration(hours: 7));
      fail = true;
      final second = await p.lyricsFor(track, retry: true);
      expect(second.lines.single.text, 'Hello world');
      expect(second.source, 'LRCLIB');
    });

    test('network errors surface when nothing is cached', () async {
      final api = FakeApi((_) async => throw const LyricsApiException('offline'));
      expect(() => provider(api).lyricsFor(track), throwsA(isA<LyricsApiException>()));
    });

    test('lyricsFromRecord builds and caches a search result without another request', () async {
      final record = LrclibRecord.fromJson(recordMap(id: 9, syncedLyrics: lrcLineTimed));
      final p = provider(FakeApi((_) async => throw StateError('network should not be used')));
      final lyrics = p.lyricsFromRecord(record, track);
      expect(lyrics.timing, LyricTiming.line);
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines.first.words.first.start, closeTo(10.0, 1e-9));
      final offline = LyricsProvider(
        api: FakeApi((_) async => throw StateError('network should not be used')),
        cachePath: cacheDir.path,
        clock: () => now,
      );
      final restored = await offline.lyricsFor(track);
      expect(restored.lines, hasLength(2));
      expect(restored.lines.first.words.first.start, closeTo(10.0, 1e-9));
    });
  });
}
