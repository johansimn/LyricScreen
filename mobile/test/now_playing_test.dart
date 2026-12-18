import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/lrclib.dart';
import 'package:lyricscreen_mobile/core/now_playing.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/state/lyric_controller.dart';

/// A scripted system media session.
class _FakePlayer extends PlayerSource {
  PlayerReading? Function(double host)? reading;
  final List<String> commands = [];

  @override
  Future<PlayerReading?> read(double Function() hostNow) async => reading?.call(hostNow());

  @override
  Future<Uint8List?> artwork(PlayerReading reading) async => null;

  @override
  Future<PlayerAccess> access() async => PlayerAccess.granted;

  @override
  Future<void> requestAccess() async => commands.add('access');
  @override
  Future<void> playPause() async => commands.add('playPause');
  @override
  Future<void> next() async => commands.add('next');
  @override
  Future<void> previous() async => commands.add('previous');
  @override
  Future<void> seek(double seconds) async => commands.add('seek ${seconds.toStringAsFixed(1)}');
}

class _Api implements LyricsApi {
  final List<Uri> requests = [];

  @override
  Future<ApiResponse> get(Uri uri) async {
    requests.add(uri);
    if (uri.path.endsWith('/get')) {
      return ApiResponse(
        200,
        jsonEncode({
          'id': 7,
          'trackName': uri.queryParameters['track_name'],
          'artistName': uri.queryParameters['artist_name'],
          'albumName': uri.queryParameters['album_name'],
          'duration': 200,
          'instrumental': false,
          'syncedLyrics': '[00:10.00] First line here\n[00:14.00] Second line here\n',
          'plainLyrics': 'First line here\nSecond line here',
        }),
      );
    }
    return const ApiResponse(404, null);
  }
}

PlayerReading _reading(
  double host, {
  String title = 'Real Song',
  double position = 12,
  bool playing = true,
  String app = 'Spotify',
}) =>
    PlayerReading(
      app: app,
      title: title,
      artist: 'Real Artist',
      album: 'Real Album',
      duration: 200,
      position: position,
      playing: playing,
      readAt: host,
    );

void main() {
  late Directory dir;
  late AppSettings settings;
  late LyricController controller;
  late _FakePlayer player;
  late _Api api;
  var host = 100.0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lyricscreen_now_playing_');
    settings = AppSettings.memory();
    api = _Api();
    host = 100.0;
    controller = LyricController(
      settings: settings,
      provider: LyricsProvider(api: api, cachePath: dir.path),
      hostClock: () => host,
      loop: false,
    );
    player = _FakePlayer();
  });

  tearDown(() {
    controller.dispose();
    settings.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('follows the playing track: its lyrics, its clock and its controls', () async {
    player.reading = (h) => _reading(h);
    controller.attachPlayers(player);
    await controller.pollPlayersNow();
    expect(controller.following, isTrue);
    expect(controller.playerApp, 'Spotify');
    expect(controller.track.title, 'Real Song');
    expect(controller.playing, isTrue);
    // The lyrics arrive from LRCLIB for that track.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.lyricsState, LyricsState.found);
    expect(controller.lyrics.lines.first.displayText, 'First line here');
    expect(api.requests.any((u) => u.queryParameters['track_name'] == 'Real Song'), isTrue);

    // The song clock runs from the player's position.
    host = 101;
    controller.tick();
    expect(controller.time, closeTo(13, 0.1));

    // Transport goes to the player instead of the demo clock.
    controller.togglePlay();
    controller.nextTrack();
    controller.seek(42);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(player.commands, containsAll(['playPause', 'next', 'seek 42.0']));
  });

  test('a new song resets the nudge, and a pause stops the clock', () async {
    var title = 'Real Song';
    var playing = true;
    var position = 12.0;
    player.reading = (h) => _reading(h, title: title, playing: playing, position: position);
    controller.attachPlayers(player);
    await controller.pollPlayersNow();
    controller.offset = 0.4;
    expect(controller.offset, 0.4);

    title = 'Next Song';
    position = 0.5;
    host = 102;
    await controller.pollPlayersNow();
    expect(controller.track.title, 'Next Song');
    expect(controller.offset, 0);

    playing = false;
    position = 3;
    host = 105;
    await controller.pollPlayersNow();
    expect(controller.playing, isFalse);
    // Like the Mac's clock it never steps back by less than its hold limit: it stops where it is.
    controller.tick();
    final stopped = controller.time;
    expect(stopped, closeTo(3.5, 0.1));
    host = 110;
    controller.tick();
    expect(controller.time, stopped);
  });

  test('picking a demo leaves the player until its song changes, and the setting turns it off', () async {
    var title = 'Real Song';
    player.reading = (h) => _reading(h, title: title);
    controller.attachPlayers(player);
    await controller.pollPlayersNow();
    expect(controller.following, isTrue);

    controller.loadDemoTrack(demoTracks[1]);
    await controller.pollPlayersNow();
    expect(controller.following, isFalse);
    expect(controller.track.id, demoTracks[1].track.id);

    title = 'Another Song';
    await controller.pollPlayersNow();
    expect(controller.following, isTrue);
    expect(controller.track.title, 'Another Song');

    settings.setFollowPlayers(false);
    expect(controller.following, isFalse);
  });

  test('nothing playing keeps the demo', () async {
    player.reading = (_) => null;
    controller.attachPlayers(player);
    await controller.pollPlayersNow();
    expect(controller.following, isFalse);
    expect(controller.track.id, demoTracks.first.track.id);
  });

  test('the channel source reports nothing without a native side', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final source = ChannelPlayerSource();
    expect(await source.read(() => 0), isNull);
    expect(await source.access(), PlayerAccess.unsupported);
  });
}
