import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'now_playing.dart';

/// The Spotify app registered for LyricScreen at developer.spotify.com (redirect URI below). A
/// client ID is public: sign-in uses PKCE, with no secret. Build with
/// `--dart-define=SPOTIFY_CLIENT_ID=...` to use another app.
const spotifyClientId = String.fromEnvironment('SPOTIFY_CLIENT_ID', defaultValue: 'f90e79eeef32494fa7cd173dd45a9687');

/// The redirect URI registered with that app. iOS hands it back to the app's sign-in sheet.
const spotifyRedirectUri = 'lyricscreen://spotify-callback';

const _scopes = 'user-read-currently-playing user-read-playback-state user-modify-playback-state';

/// Spotify through its Web API, for iOS (which shares no other app's player): what's playing,
/// where in the song, and play/pause, skip and seek. Asks Spotify about every 1.5 s; between asks
/// the controller's clock runs the reading on, as it does for every player. Works whether Spotify
/// plays on this phone, a computer or a speaker.
class SpotifyPlayerSource extends PlayerSource {
  SpotifyPlayerSource({MethodChannel? channel, HttpClient? client})
      : _channel = channel ?? const MethodChannel('lyricscreen/spotify'),
        _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 6));

  final MethodChannel _channel;
  final HttpClient _client;

  static bool get supported => !kIsWeb && Platform.isIOS && spotifyClientId.isNotEmpty;

  /// The app's Spotify source (iOS), for the Connect button.
  static SpotifyPlayerSource? shared;

  /// Whether a Spotify account is signed in (false until [load] has run).
  final ValueNotifier<bool> connected = ValueNotifier(false);

  String? _access, _refresh;
  double _expiresAt = 0; // seconds since epoch
  bool _loaded = false;

  PlayerReading? _last;
  double _lastFetch = -1e9; // host time
  double _backoffUntil = 0; // host time; set by a 429
  Future<PlayerReading?>? _inFlight;

  /// How long a reading is reused before Spotify is asked again.
  static const refreshEvery = 1.5;

  static double _wall() => DateTime.now().millisecondsSinceEpoch / 1000;

  /// Reads the saved sign-in from the Keychain.
  Future<void> load() async {
    if (_loaded || !supported) return;
    _loaded = true;
    try {
      final saved = await _channel.invokeMethod<String>('loadToken');
      if (saved != null && saved.isNotEmpty) {
        _refresh = saved;
        connected.value = true;
      }
    } on MissingPluginException {
      // No native side (tests).
    } on PlatformException {
      // Keychain unavailable: stay signed out.
    }
  }

  /// Opens Spotify's sign-in sheet; true once signed in.
  /// Signs in through Spotify's own page. True when connected, false when it failed, null when
  /// the user closed the sheet.
  Future<bool?> connect() async {
    if (!supported) return false;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('authorize', {
        'clientId': spotifyClientId,
        'redirectUri': spotifyRedirectUri,
        'scopes': _scopes,
      });
      final code = m?['code'] as String?, verifier = m?['verifier'] as String?;
      if (code == null || verifier == null) return false;
      final ok = await _token({
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': spotifyRedirectUri,
        'client_id': spotifyClientId,
        'code_verifier': verifier,
      });
      connected.value = ok;
      return ok;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      return e.code == 'cancelled' ? null : false;
    }
  }

  /// Forgets the sign-in on this phone.
  Future<void> disconnect() async {
    _access = _refresh = null;
    _expiresAt = 0;
    _last = null;
    connected.value = false;
    try {
      await _channel.invokeMethod<void>('deleteToken');
    } on MissingPluginException {
      // Tests.
    } on PlatformException {
      // Nothing saved.
    }
  }

  Future<bool> _token(Map<String, String> form) async {
    try {
      final req = await _client.postUrl(Uri.https('accounts.spotify.com', '/api/token'));
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write(Uri(queryParameters: form).query);
      final res = await req.close().timeout(const Duration(seconds: 10));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        // A refresh token Spotify no longer accepts means signing in again.
        if (form['grant_type'] == 'refresh_token' && (res.statusCode == 400 || res.statusCode == 401)) await disconnect();
        return false;
      }
      final j = jsonDecode(body) as Map<String, dynamic>;
      _access = j['access_token'] as String?;
      _expiresAt = _wall() + ((j['expires_in'] as num?)?.toDouble() ?? 3600) - 60;
      final refresh = j['refresh_token'] as String?;
      if (refresh != null && refresh != _refresh) {
        _refresh = refresh;
        try {
          await _channel.invokeMethod<void>('saveToken', refresh);
        } on PlatformException {
          // Kept for this session only.
        }
      }
      return _access != null;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _bearer() async {
    if (_access != null && _wall() < _expiresAt) return _access;
    final refresh = _refresh;
    if (refresh == null) return null;
    final ok = await _token({'grant_type': 'refresh_token', 'refresh_token': refresh, 'client_id': spotifyClientId});
    return ok ? _access : null;
  }

  Future<(int, String)?> _api(String method, String path, {Map<String, String>? query}) async {
    final token = await _bearer();
    if (token == null) return null;
    try {
      final req = await _client.openUrl(method, Uri.https('api.spotify.com', '/v1$path', query));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (method != 'GET') req.contentLength = 0;
      final res = await req.close().timeout(const Duration(seconds: 6));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 401) _access = null; // expired early: refresh next time
      return (res.statusCode, body);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PlayerReading?> read(double Function() hostNow) async {
    if (!connected.value) return null;
    final now = hostNow();
    final last = _last;
    // Reuse the last reading for a while: the controller runs its position on from readAt.
    final nearEnd = last != null && last.playing && last.duration > 0 && last.position + (now - last.readAt) > last.duration - 0.4;
    if (now < _backoffUntil || (now - _lastFetch < refreshEvery && !nearEnd)) return last;
    return _inFlight ??= _fetch(hostNow).whenComplete(() => _inFlight = null);
  }

  Future<PlayerReading?> _fetch(double Function() hostNow) async {
    final t0 = hostNow();
    final r = await _api('GET', '/me/player', query: {'additional_types': 'track,episode'});
    final t1 = hostNow();
    _lastFetch = t1;
    if (r == null) return _last;
    final (status, body) = r;
    if (status == 429) {
      _backoffUntil = t1 + 5;
      return _last;
    }
    if (status == 204 || status != 200 || body.isEmpty) return _last = null;
    final j = jsonDecode(body) as Map<String, dynamic>;
    final item = j['item'] as Map<String, dynamic>?;
    if (item == null) return _last = null;
    final album = item['album'] as Map<String, dynamic>?;
    final show = item['show'] as Map<String, dynamic>?;
    final artists = [for (final a in (item['artists'] as List? ?? const [])) (a as Map)['name'] as String? ?? ''];
    final images = (album?['images'] ?? item['images']) as List?;
    return _last = PlayerReading(
      app: 'Spotify',
      title: (item['name'] as String? ?? '').trim(),
      artist: artists.where((a) => a.isNotEmpty).join(', ').isNotEmpty ? artists.where((a) => a.isNotEmpty).join(', ') : (show?['name'] as String? ?? ''),
      album: (album?['name'] ?? show?['name']) as String? ?? '',
      duration: ((item['duration_ms'] as num?) ?? 0) / 1000,
      position: (((j['progress_ms'] as num?) ?? 0) / 1000).toDouble(),
      playing: j['is_playing'] == true,
      readAt: (t0 + t1) / 2,
      uncertainty: ((t1 - t0) / 2).clamp(0.01, 0.5).toDouble(),
      artworkUrl: images != null && images.isNotEmpty ? (images.first as Map)['url'] as String? : null,
      // A phone playing is taken to be this one; a computer or speaker has its own delay.
      onThisDevice: ((j['device'] as Map?)?['type'] as String?)?.toLowerCase() == 'smartphone',
    );
  }

  @override
  Future<Uint8List?> artwork(PlayerReading reading) async {
    final url = reading.artworkUrl;
    return url == null ? null : fetchArtwork(url);
  }

  @override
  Future<PlayerAccess> access() async => connected.value ? PlayerAccess.granted : PlayerAccess.needed;

  @override
  Future<void> requestAccess() async {
    await connect();
  }

  Future<void> _control(String method, String path, {Map<String, String>? query}) async {
    await _api(method, path, query: query);
    _lastFetch = -1e9; // read the result on the next poll
  }

  @override
  Future<void> playPause() async {
    final playing = _last?.playing ?? false;
    await _control('PUT', playing ? '/me/player/pause' : '/me/player/play');
  }

  @override
  Future<void> next() => _control('POST', '/me/player/next');
  @override
  Future<void> previous() => _control('POST', '/me/player/previous');
  @override
  Future<void> seek(double seconds) => _control('PUT', '/me/player/seek', query: {'position_ms': '${(seconds * 1000).round()}'});

  @override
  void dispose() {
    _client.close(force: true);
    connected.dispose();
  }
}

/// iOS: the Music app and Spotify together. Follows whichever is playing; when both are, the one
/// it was already following, and when neither is, the last one that played.
class CombinedPlayerSource extends PlayerSource {
  CombinedPlayerSource(this.music, this.spotify);

  final PlayerSource music;
  final SpotifyPlayerSource spotify;
  PlayerSource? _current;
  PlayerReading? _currentReading;

  @override
  Future<PlayerReading?> read(double Function() hostNow) async {
    final results = await Future.wait([music.read(hostNow), spotify.read(hostNow)]);
    final m = results[0], s = results[1];
    PlayerSource? pick;
    if (s?.playing == true && m?.playing == true) {
      pick = _current ?? spotify;
    } else if (s?.playing == true) {
      pick = spotify;
    } else if (m?.playing == true) {
      pick = music;
    } else if (_current == spotify && s != null) {
      pick = spotify;
    } else if (_current == music && m != null) {
      pick = music;
    } else {
      pick = s != null ? spotify : (m != null ? music : null);
    }
    _current = pick;
    return _currentReading = pick == spotify ? s : (pick == music ? m : null);
  }

  PlayerSource get _target => _current ?? (spotify.connected.value ? spotify : music);

  @override
  Future<Uint8List?> artwork(PlayerReading reading) =>
      reading.app == 'Spotify' ? spotify.artwork(reading) : music.artwork(reading);

  /// The Music app's permission, unless Spotify is signed in (then nothing needs allowing).
  @override
  Future<PlayerAccess> access() async {
    if (spotify.connected.value) return PlayerAccess.granted;
    return music.access();
  }

  @override
  Future<void> requestAccess() => music.requestAccess();

  @override
  Future<void> playPause() => _target.playPause();
  @override
  Future<void> next() => _target.next();
  @override
  Future<void> previous() => _target.previous();
  @override
  Future<void> seek(double seconds) => _target.seek(seconds);

  /// The reading last followed (for tests).
  PlayerReading? get currentReading => _currentReading;

  @override
  void dispose() {
    music.dispose();
    spotify.dispose();
  }
}
