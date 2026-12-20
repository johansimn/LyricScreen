import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/now_playing.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/spotify_source.dart';
import 'package:lyricscreen_mobile/state/lyric_controller.dart';

PlayerReading _r(String app, double host, {bool playing = true, String title = 'Song', bool here = true}) => PlayerReading(
      app: app,
      title: title,
      artist: 'Artist',
      album: 'Album',
      duration: 200,
      position: 10,
      playing: playing,
      readAt: host,
      onThisDevice: here,
    );

class _Music extends PlayerSource {
  PlayerReading? Function(double host)? reading;
  final List<String> commands = [];
  @override
  Future<PlayerReading?> read(double Function() hostNow) async => reading?.call(hostNow());
  @override
  Future<Uint8List?> artwork(PlayerReading reading) async => null;
  @override
  Future<PlayerAccess> access() async => PlayerAccess.needed;
  @override
  Future<void> requestAccess() async {}
  @override
  Future<void> playPause() async => commands.add('music playPause');
  @override
  Future<void> next() async => commands.add('music next');
  @override
  Future<void> previous() async {}
  @override
  Future<void> seek(double seconds) async {}
}

class _Spotify extends SpotifyPlayerSource {
  PlayerReading? Function(double host)? reading;
  final List<String> commands = [];
  @override
  Future<PlayerReading?> read(double Function() hostNow) async => reading?.call(hostNow());
  @override
  Future<void> playPause() async => commands.add('spotify playPause');
  @override
  Future<void> next() async => commands.add('spotify next');
}

void main() {
  group('CombinedPlayerSource (iOS: the Music app and Spotify)', () {
    late _Music music;
    late _Spotify spotify;
    late CombinedPlayerSource both;
    setUp(() {
      music = _Music();
      spotify = _Spotify();
      both = CombinedPlayerSource(music, spotify);
    });

    test('follows whichever is playing, and controls that one', () async {
      music.reading = (h) => _r('Apple Music', h, playing: false);
      spotify.reading = (h) => _r('Spotify', h);
      expect((await both.read(() => 1))?.app, 'Spotify');
      await both.next();
      expect(spotify.commands, ['spotify next']);

      music.reading = (h) => _r('Apple Music', h);
      spotify.reading = (h) => _r('Spotify', h, playing: false);
      expect((await both.read(() => 2))?.app, 'Apple Music');
      await both.playPause();
      expect(music.commands, ['music playPause']);
    });

    test('keeps the one it follows when both play, and the last one when both pause', () async {
      music.reading = (h) => _r('Apple Music', h);
      spotify.reading = (h) => null;
      expect((await both.read(() => 1))?.app, 'Apple Music');
      spotify.reading = (h) => _r('Spotify', h);
      expect((await both.read(() => 2))?.app, 'Apple Music');
      music.reading = (h) => _r('Apple Music', h, playing: false);
      spotify.reading = (h) => _r('Spotify', h, playing: false);
      expect((await both.read(() => 3))?.app, 'Apple Music');
    });

    test("needs no Music app permission once Spotify is signed in", () async {
      expect(await both.access(), PlayerAccess.needed);
      spotify.connected.value = true;
      expect(await both.access(), PlayerAccess.granted);
    });
  });

  group('speaker delay (the Mac OutputLatency)', () {
    test('is compensated only when the sound plays on this device', () async {
      final settings = AppSettings.memory();
      var host = 100.0;
      final controller = LyricController(settings: settings, hostClock: () => host, loop: false);
      final player = _Music();
      var here = true;
      player.reading = (h) => _r('Spotify', h, here: here);
      controller.attachPlayers(player);
      controller.deviceLatency = 0.2;
      await controller.pollPlayersNow();
      expect(controller.compensatedLatency, closeTo(0.2, 1e-9));
      host = 101;
      controller.tick();
      // 10 s at readAt 100, one second on, lit 0.2 s later for the AirPods (plus the 25 ms lead).
      expect(controller.time, closeTo(10.825, 0.05));

      here = false;
      host = 102;
      await controller.pollPlayersNow();
      expect(controller.compensatedLatency, 0);
      controller.dispose();
      settings.dispose();
    });
  });
}
