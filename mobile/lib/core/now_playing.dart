import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'spotify_source.dart';

/// One reading of the system's now-playing session (Swift `PlayerSnapshot`).
@immutable
class PlayerReading {
  const PlayerReading({
    required this.app,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.position,
    required this.playing,
    required this.readAt,
    this.uncertainty = 0.01,
    this.artworkUrl,
    this.onThisDevice = true,
  });

  /// The player's name as the system reports it: Spotify, Apple Music, a browser...
  final String app;
  final String title, artist, album;

  /// Seconds; 0 when the player does not say.
  final double duration;

  /// Seconds into the track at [readAt].
  final double position;
  final bool playing;

  /// Host time (the controller's clock) halfway through the request.
  final double readAt;

  /// Half the request's round trip: how far off [readAt] can be.
  final double uncertainty;
  final String? artworkUrl;

  /// The sound comes out of this device, so its output latency applies (false for Spotify
  /// playing on a computer or a speaker).
  final bool onThisDevice;

  bool get hasTrack => title.trim().isNotEmpty;

  TrackInfo get track => TrackInfo(
        id: 'player:${app.toLowerCase()}|$title|$artist|$album',
        title: title,
        artist: artist,
        album: album,
        duration: duration,
        artworkUrl: artworkUrl,
      );
}

/// Whether this app may read the system's now-playing session.
enum PlayerAccess {
  /// Readings work.
  granted,

  /// The user has to allow it first (Android notification access, iOS media library).
  needed,

  /// This platform has no session the app can read (or the native side is missing).
  unsupported,
}

/// Reads and controls the system's now-playing session. One implementation per platform.
abstract class PlayerSource {
  /// The current session, or null when nothing is playing or paused with a track.
  Future<PlayerReading?> read(double Function() hostNow);

  /// The current track's cover art, encoded (PNG or JPEG), when the player shares it.
  Future<Uint8List?> artwork(PlayerReading reading);

  Future<PlayerAccess> access();

  /// Opens the system prompt or settings page where the user can allow access.
  Future<void> requestAccess();

  Future<void> playPause();
  Future<void> next();
  Future<void> previous();
  Future<void> seek(double seconds);

  void dispose() {}

  /// The reader for the platform the app runs on, or null where there is none.
  static PlayerSource? forPlatform() {
    if (kIsWeb) return null;
    if (Platform.isLinux) return MprisPlayerSource();
    // iOS shares only the Music app's player, so Spotify comes through its Web API once connected.
    if (Platform.isIOS && SpotifyPlayerSource.supported) {
      final spotify = SpotifyPlayerSource.shared = SpotifyPlayerSource();
      unawaited(spotify.load());
      return CombinedPlayerSource(ChannelPlayerSource(), spotify);
    }
    if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) return ChannelPlayerSource();
    return null;
  }
}

/// Windows (system media transport controls), Android (media sessions) and iOS (the Music app):
/// native code in each runner answers on `lyricscreen/now_playing`.
class ChannelPlayerSource extends PlayerSource {
  ChannelPlayerSource([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('lyricscreen/now_playing');

  final MethodChannel _channel;

  @override
  Future<PlayerReading?> read(double Function() hostNow) async {
    final t0 = hostNow();
    final Map<Object?, Object?>? m;
    try {
      m = await _channel.invokeMapMethod<Object?, Object?>('read');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    final t1 = hostNow();
    if (m == null) return null;
    final title = (m['title'] as String?)?.trim() ?? '';
    if (title.isEmpty) return null;
    return PlayerReading(
      app: (m['app'] as String?)?.trim().isNotEmpty == true ? (m['app'] as String).trim() : 'Media',
      title: title,
      artist: (m['artist'] as String?)?.trim() ?? '',
      album: (m['album'] as String?)?.trim() ?? '',
      duration: (m['duration'] as num?)?.toDouble() ?? 0,
      position: ((m['position'] as num?)?.toDouble() ?? 0).clamp(0, double.infinity).toDouble(),
      playing: m['playing'] == true,
      readAt: (t0 + t1) / 2,
      uncertainty: ((t1 - t0) / 2).clamp(0.002, 0.25).toDouble(),
      artworkUrl: m['artworkUrl'] as String?,
    );
  }

  @override
  Future<Uint8List?> artwork(PlayerReading reading) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('artwork');
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    final url = reading.artworkUrl;
    return url == null ? null : fetchArtwork(url);
  }

  @override
  Future<PlayerAccess> access() async {
    try {
      final s = await _channel.invokeMethod<String>('access');
      return switch (s) {
        'granted' => PlayerAccess.granted,
        'needed' => PlayerAccess.needed,
        _ => PlayerAccess.unsupported,
      };
    } on MissingPluginException {
      return PlayerAccess.unsupported;
    } on PlatformException {
      return PlayerAccess.unsupported;
    }
  }

  Future<void> _call(String method, [Object? arg]) async {
    try {
      await _channel.invokeMethod<void>(method, arg);
    } on MissingPluginException {
      // No native side: nothing to control.
    } on PlatformException {
      // The player refused (or went away): the next poll shows the truth.
    }
  }

  @override
  Future<void> requestAccess() => _call('requestAccess');
  @override
  Future<void> playPause() => _call('playPause');
  @override
  Future<void> next() => _call('next');
  @override
  Future<void> previous() => _call('previous');
  @override
  Future<void> seek(double seconds) => _call('seek', seconds);
}

/// Linux: every MPRIS player on the session bus (Spotify, Rhythmbox, browsers, VLC...).
class MprisPlayerSource extends PlayerSource {
  MprisPlayerSource();

  DBusClient? _client;
  String? _current; // bus name of the player we follow
  final Map<String, String> _identity = <String, String>{};
  String? _trackId;

  static const _player = 'org.mpris.MediaPlayer2.Player';
  static final _path = DBusObjectPath('/org/mpris/MediaPlayer2');

  DBusClient get _bus => _client ??= DBusClient.session();

  @override
  Future<PlayerReading?> read(double Function() hostNow) async {
    try {
      final names = (await _bus.listNames()).where((n) => n.startsWith('org.mpris.MediaPlayer2.')).toList();
      if (names.isEmpty) return null;
      PlayerReading? best;
      String? bestName;
      var bestScore = -1;
      for (final name in names) {
        final t0 = hostNow();
        final obj = DBusRemoteObject(_bus, name: name, path: _path);
        final props = await obj.getAllProperties(_player).timeout(const Duration(milliseconds: 600));
        final t1 = hostNow();
        final status = props['PlaybackStatus']?.asString() ?? 'Stopped';
        final meta = props['Metadata'];
        if (meta == null || status == 'Stopped') continue;
        final dict = meta.asStringVariantDict();
        String str(String k) {
          final v = dict[k];
          if (v == null) return '';
          if (v is DBusString) return v.value;
          if (v is DBusArray) return v.children.whereType<DBusString>().map((s) => s.value).join(', ');
          return '';
        }

        final title = str('xesam:title');
        if (title.trim().isEmpty) continue;
        final length = dict['mpris:length'];
        final micros = length is DBusInt64 ? length.value : (length is DBusUint64 ? length.value : 0);
        final position = props['Position'];
        final posMicros = position is DBusInt64 ? position.value : 0;
        final app = _identity[name] ??= await _identityOf(obj, name);
        final id = dict['mpris:trackid'];
        final playing = status == 'Playing';
        final reading = PlayerReading(
          app: app,
          title: title,
          artist: str('xesam:artist'),
          album: str('xesam:album'),
          duration: micros / 1e6,
          position: posMicros / 1e6,
          playing: playing,
          readAt: (t0 + t1) / 2,
          uncertainty: ((t1 - t0) / 2).clamp(0.002, 0.25).toDouble(),
          artworkUrl: str('mpris:artUrl').isEmpty ? null : str('mpris:artUrl'),
        );
        // The playing player wins, Spotify first; otherwise stay with the one we follow.
        final score = (playing ? 4 : 0) + (name == _current ? 2 : 0) + (name.contains('spotify') ? 1 : 0);
        if (score > bestScore) {
          bestScore = score;
          best = reading;
          bestName = name;
          _trackId = id is DBusObjectPath ? id.value : (id is DBusString ? id.value : null);
        }
      }
      _current = bestName;
      return best;
    } catch (_) {
      return null;
    }
  }

  Future<String> _identityOf(DBusRemoteObject obj, String name) async {
    try {
      final v = await obj.getProperty('org.mpris.MediaPlayer2', 'Identity');
      final s = v.asString().trim();
      if (s.isNotEmpty) return s;
    } catch (_) {}
    final short = name.substring('org.mpris.MediaPlayer2.'.length).split('.').first;
    return short.isEmpty ? 'Media' : short[0].toUpperCase() + short.substring(1);
  }

  @override
  Future<Uint8List?> artwork(PlayerReading reading) async {
    final url = reading.artworkUrl;
    if (url == null) return null;
    if (url.startsWith('file://')) {
      try {
        return await File(Uri.parse(url).toFilePath()).readAsBytes();
      } catch (_) {
        return null;
      }
    }
    return fetchArtwork(url);
  }

  @override
  Future<PlayerAccess> access() async => PlayerAccess.granted;

  @override
  Future<void> requestAccess() async {}

  Future<void> _call(String method, [List<DBusValue> args = const []]) async {
    final name = _current;
    if (name == null) return;
    try {
      await DBusRemoteObject(_bus, name: name, path: _path).callMethod(_player, method, args);
    } catch (_) {}
  }

  @override
  Future<void> playPause() => _call('PlayPause');
  @override
  Future<void> next() => _call('Next');
  @override
  Future<void> previous() => _call('Previous');

  @override
  Future<void> seek(double seconds) async {
    final id = _trackId;
    if (id == null || !id.startsWith('/')) return;
    await _call('SetPosition', [DBusObjectPath(id), DBusInt64((seconds * 1e6).round())]);
  }

  @override
  void dispose() {
    final c = _client;
    _client = null;
    if (c != null) unawaited(c.close());
  }
}

/// Downloads cover art from an http(s) URL (Spotify's covers live on its CDN).
Future<Uint8List?> fetchArtwork(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final req = await client.getUrl(uri);
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
      if (builder.length > 8 << 20) return null;
    }
    return builder.takeBytes();
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
