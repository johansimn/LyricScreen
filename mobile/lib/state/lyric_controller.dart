import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../core/album_colors.dart';
import '../core/demo_content.dart';
import '../core/lrclib.dart';
import '../core/models.dart';
import '../core/now_playing.dart';
import '../core/palette_fixtures.dart';
import '../core/playback_clock.dart';
import '../core/settings.dart';

/// Where the current lyrics stand, as the Mac's status checklist shows it.
enum LyricsState { idle, loading, found, plain, notFound, unavailable }

/// Owns the current track (a player's, a demo or a search result), its lyrics, album palette and
/// song clock. With a [PlayerSource] attached it follows the system's now-playing session the way
/// the Mac's `NowPlaying` follows Spotify and Apple Music.
class LyricController extends ChangeNotifier {
  LyricController({
    required this.settings,
    LyricsProvider? provider,
    List<DemoTrack>? tracks,
    double Function()? hostClock,
    bool loop = true,
  })  : provider = provider ?? LyricsProvider(),
        tracks = tracks ?? demoTracks,
        // ignore: prefer_initializing_formals
        _hostClock = hostClock,
        // ignore: prefer_initializing_formals
        _loop = loop {
    _stopwatch.start();
    _current = this.tracks.first;
    _lyrics = StyleSample.lyrics;
    _palettes = _current.palettes;
    _cover = _current.fixture;
    _duration = _current.track.duration;
    _clock.seek(0, host: 0, playing: false);
  }

  final AppSettings settings;
  final LyricsProvider provider;
  final List<DemoTrack> tracks;
  final double Function()? _hostClock;
  final bool _loop;
  final Stopwatch _stopwatch = Stopwatch();

  final PlaybackClock _clock = PlaybackClock();
  final FrameTimeGuard _guard = FrameTimeGuard();

  late DemoTrack _current;
  late Lyrics _lyrics;
  late AlbumPalettes _palettes;
  PaletteFixture? _cover;
  double _duration = StyleSample.length;
  double _time = 0;
  double _host = 0;
  bool _playing = false;
  bool _atEnd = false;
  int _loadSerial = 0;

  // Following the system's now-playing session.
  PlayerSource? _source;
  Timer? _pollTimer;
  bool _inFlight = false;
  bool _followUp = false;
  PlayerReading? _reading;
  String? _followedId;
  String? _dismissedId;
  double? _lastReadAt;
  Uint8List? _coverImage;
  PlayerAccess _access = PlayerAccess.unsupported;
  LyricsState _lyricsState = LyricsState.idle;
  double _offset = 0;
  int _artSerial = 0;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  DemoTrack get current => _current;
  TrackInfo get track => _current.track;
  Lyrics get lyrics => _lyrics;
  PaletteFixture? get coverFixture => _cover;
  double get duration => _duration;
  double get time => _time;
  double get hostTime => _host;
  bool get playing => _playing;
  bool get atEnd => _atEnd;
  bool get loop => _loop;
  PlaybackClock get clock => _clock;

  /// True while the stage shows the track a player reports.
  bool get following => _followedId != null;

  /// The player being followed (Spotify, Apple Music, a browser...).
  String? get playerApp => following ? _reading?.app : null;

  /// Whether a player could be followed at all, and whether the user still has to allow it.
  PlayerAccess get playerAccess => _access;
  bool get canFollowPlayers => _source != null;
  LyricsState get lyricsState => _lyricsState;

  /// The current player track's cover, encoded, when the player shares it.
  Uint8List? get coverImage => following ? _coverImage : null;

  /// The audio route's delay on this device (seconds), compensated for players that play here.
  double get deviceLatency => _deviceLatency;
  double _deviceLatency = 0;
  set deviceLatency(double value) {
    _deviceLatency = value.isFinite ? value.clamp(0.0, 0.6).toDouble() : 0;
    _clock.outputLatency = (_reading?.onThisDevice ?? true) ? _deviceLatency : 0;
    notifyListeners();
  }

  /// The delay being compensated right now (0 when the followed player plays elsewhere).
  double get compensatedLatency => _clock.outputLatency;

  /// Per-song timing nudge in seconds (positive shows lyrics later). Resets when the song changes.
  double get offset => _offset;
  set offset(double value) {
    _offset = value.clamp(-5.0, 5.0).toDouble();
    _clock.userOffset = -_offset;
    notifyListeners();
  }

  AlbumPalettes get palettes => _palettes;
  AlbumPalette get albumPalette => _palettes[settings.colorMatch];
  LyricColors get colors => settings.colorsFor(albumPalette);
  AlbumBackground? get albumBackground => settings.backdropFor(albumPalette);

  /// The host clock used by the demo player and tests.
  double nowHost() {
    final h = _hostClock?.call() ?? (_stopwatch.elapsedMicroseconds / 1000000.0);
    if (h > _host) _host = h;
    return _host;
  }

  void setLoop(bool value) {
    if (_loop == value) return;
    // loop is final on controllers created by the app; retained for API completeness in UI copy.
  }

  void tick() {
    if (_hostClock == null && !_stopwatch.isRunning) _stopwatch.start();
    final now = nowHost();
    var t = _guard.publish(_clock, now);
    if (!following && _playing && _duration > 0 && t >= _duration) {
      if (_loop) {
        _clock.play(position: 0, now: now);
        t = _guard.publish(_clock, now);
        _atEnd = false;
      } else {
        _clock.pause(host: now);
        _playing = false;
        _atEnd = true;
        t = _duration;
      }
    }
    if (t != _time) {
      _time = t;
      notifyListeners();
    } else if (!_playing && _atEnd && t != _time) {
      _time = t;
      notifyListeners();
    }
  }

  void togglePlay() {
    final source = _source;
    if (following && source != null) {
      unawaited(source.playPause().then((_) => _pollSoon()));
      return;
    }
    final now = nowHost();
    if (_playing) {
      _clock.pause(host: now);
      _playing = false;
    } else {
      final position = (_duration > 0 && _time >= _duration - 0.02) ? 0.0 : _time.clamp(0.0, _duration);
      _clock.play(position: position, now: now);
      _playing = true;
      _atEnd = false;
    }
    notifyListeners();
  }

  void seek(double position) {
    final source = _source;
    if (following && source != null) {
      unawaited(source.seek(position.clamp(0.0, _duration <= 0 ? 0.0 : _duration).toDouble()).then((_) => _pollSoon()));
      return;
    }
    final now = nowHost();
    final p = position.clamp(0.0, _duration <= 0 ? 0.0 : _duration).toDouble();
    _clock.seek(p, host: now, playing: _playing);
    final resumed = _guard.publish(_clock, now);
    _time = resumed;
    _atEnd = false;
    notifyListeners();
  }

  void loadDemoTrack(DemoTrack demo) {
    _leavePlayer();
    _current = demo;
    _lyrics = StyleSample.lyrics;
    _palettes = demo.palettes;
    _cover = demo.fixture;
    _duration = demo.track.duration;
    _resetClock(nowHost());
  }

  /// Loads lyrics fetched from LRCLIB and switches the live player to that track.
  void useFetchedTrack(TrackInfo info, Lyrics fetched) {
    _leavePlayer();
    // LRCLIB has no cover art; use a stable generated cover so the cover and palette agree.
    var seed = 17;
    for (final unit in '${info.id}|${info.title}|${info.artist}'.codeUnits) {
      seed = ((seed * 31) ^ unit) & 0x7fffffff;
    }
    final fixture = paletteFixtures[seed % paletteFixtures.length];
    _current = DemoTrack(track: info, fixture: fixture);
    _lyrics = fetched;
    _palettes = _current.palettes;
    _cover = fixture;
    final lastEnd = fetched.lines.isEmpty ? 0.0 : fetched.lines.map((l) => l.end).reduce((a, b) => a > b ? a : b);
    final estDur = fetched.estimatedDuration ?? (fetched.lines.isEmpty ? 0.0 : (fetched.lines.length * 3.6).clamp(24.0, 600.0).toDouble());
    _duration = info.duration > 0 ? info.duration : (lastEnd > 0 ? lastEnd : (estDur > 0 ? estDur : 180.0));
    if (fetched.isUnsynced && fetched.estimatedDuration == null) {
      _lyrics = Lyrics(lines: fetched.lines, source: fetched.source, estimatedDuration: _duration);
    }
    _resetClock(nowHost());
  }

  /// Free-text search through LRCLIB for the Search screen.
  Future<List<LrclibRecord>> searchTracks(String query) => provider.searchTracks(query);

  /// Applies one LRCLIB search result immediately, with no second network request.
  Lyrics loadRecord(LrclibRecord record) {
    final info = TrackInfo(
      id: 'lrclib-${record.id}',
      title: record.trackName,
      artist: record.artistName,
      album: record.albumName ?? '',
      duration: record.duration ?? 0,
    );
    final fetched = provider.lyricsFromRecord(record, info);
    if (!fetched.isEmpty || fetched.isInstrumental) useFetchedTrack(info, fetched);
    return fetched;
  }

  void _resetClock(double now) {
    _clock.seek(0, host: now, playing: false);
    _guard.publish(_clock, now);
    _playing = false;
    _atEnd = false;
    _time = 0;
    notifyListeners();
  }

  /// Deterministic helper for tests and previews.
  void setTimeForTest(double t, {bool playing = false, double? host}) {
    final now = host ?? nowHost();
    _clock.seek(t.clamp(0.0, _duration).toDouble(), host: now, playing: playing);
    _time = _guard.publish(_clock, now);
    _playing = playing;
    _atEnd = false;
    notifyListeners();
  }

  /// Fetches lyrics for a searched track and applies them to the live stage.
  Future<Lyrics> loadTrackLyrics(TrackInfo info, {bool retry = false, bool useInPlayer = true}) async {
    final serial = ++_loadSerial;
    final fetched = await provider.lyricsFor(info, retry: retry);
    if (serial == _loadSerial && useInPlayer) {
      useFetchedTrack(info, fetched);
    }
    return fetched;
  }

  // MARK: Following players

  /// Starts following the system's now-playing session through [source] (null stops). Polls
  /// every 0.45 s like the Mac while [AppSettings.followPlayers] is on.
  void attachPlayers(PlayerSource? source) {
    if (identical(source, _source)) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    _source?.dispose();
    _source = source;
    settings.removeListener(_settingsChanged);
    if (source == null) {
      _leavePlayer();
      return;
    }
    settings.addListener(_settingsChanged);
    unawaited(refreshAccess());
    _settingsChanged();
  }

  Future<void> refreshAccess() async {
    final source = _source;
    if (source == null) return;
    final a = await source.access();
    if (a != _access) {
      _access = a;
      notifyListeners();
    }
  }

  /// Opens the system prompt (or settings page) that lets the app read the player.
  Future<void> requestPlayerAccess() async {
    await _source?.requestAccess();
    await refreshAccess();
  }

  void nextTrack() {
    final source = _source;
    if (following && source != null) unawaited(source.next().then((_) => _pollSoon()));
  }

  void previousTrack() {
    final source = _source;
    if (following && source != null) unawaited(source.previous().then((_) => _pollSoon()));
  }

  /// Looks the current song's lyrics up again, ignoring a remembered miss (Mac: Look Again).
  void retryLyrics() {
    final r = _reading;
    if (following && r != null) unawaited(_loadPlayerLyrics(_current.track, retry: true));
  }

  void _settingsChanged() {
    final want = settings.followPlayers && _source != null;
    if (want && _pollTimer == null) {
      _pollTimer = Timer.periodic(const Duration(milliseconds: 450), (_) => _poll());
      _poll();
    } else if (!want && _pollTimer != null) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _leavePlayer();
    }
  }

  void _pollSoon([Duration delay = const Duration(milliseconds: 80)]) {
    if (_pollTimer == null) return;
    Timer(delay, _poll);
  }

  /// Polls once and waits for that reading (after any poll already in flight).
  Future<void> pollPlayersNow() async {
    final pending = _pending;
    if (pending != null) await pending;
    await _poll();
  }

  Future<void>? _pending;

  Future<void> _poll() {
    final source = _source;
    if (source == null || _disposed) return Future<void>.value();
    if (_inFlight) {
      _followUp = true;
      return _pending ?? Future<void>.value();
    }
    _inFlight = true;
    final run = () async {
      try {
        final r = await source.read(nowHost);
        if (!identical(source, _source) || _disposed) return;
        _apply(r);
      } finally {
        _inFlight = false;
        _pending = null;
        if (_followUp && !_disposed) {
          _followUp = false;
          unawaited(_poll());
        }
      }
    }();
    _pending = run;
    return run;
  }

  void _apply(PlayerReading? r) {
    if (r == null || !r.hasTrack) {
      // Nothing is playing: keep showing the last song, stopped, as the Mac does until another plays.
      if (following && _playing) {
        final now = nowHost();
        _clock.ingest(_clock.rawSongTimeAt(now).clamp(0.0, double.infinity).toDouble(), playing: false, host: now, forceSnap: true);
        _playing = false;
        notifyListeners();
      }
      return;
    }
    final info = r.track;
    if (info.id == _dismissedId) return; // the user picked a demo or a search result over this song
    _dismissedId = null;
    final changed = info.id != _followedId;
    _reading = r;
    _clock.outputLatency = r.onThisDevice ? _deviceLatency : 0;
    if (changed) {
      _followedId = info.id;
      _startPlayerTrack(info);
    } else if (info.duration > 0 && _current.track.duration <= 0) {
      _current = DemoTrack(track: info, fixture: _current.fixture);
      _duration = info.duration;
    }
    // Each reading goes into the clock once.
    if (_lastReadAt == r.readAt && !changed) return;
    _lastReadAt = r.readAt;
    final update = _clock.ingest(
      r.position,
      playing: r.playing,
      host: r.readAt,
      uncertainty: r.uncertainty,
      now: nowHost(),
      forceSnap: changed,
    );
    final wasPlaying = _playing;
    _playing = r.playing;
    _atEnd = false;
    if (update == ClockUpdate.needsConfirmation) _pollSoon();
    if (changed || wasPlaying != _playing) notifyListeners();
  }

  void _startPlayerTrack(TrackInfo info) {
    var seed = 17;
    for (final unit in '${info.title}|${info.artist}'.codeUnits) {
      seed = ((seed * 31) ^ unit) & 0x7fffffff;
    }
    final fixture = paletteFixtures[seed % paletteFixtures.length];
    _current = DemoTrack(track: info, fixture: fixture);
    _palettes = _current.palettes;
    _cover = fixture;
    _coverImage = null;
    _duration = info.duration > 0 ? info.duration : 600;
    _lyrics = const Lyrics(lines: [], source: '');
    _offset = 0;
    _clock.userOffset = 0;
    unawaited(_loadPlayerLyrics(info));
    unawaited(_loadArtwork(info));
    notifyListeners();
  }

  Future<void> _loadPlayerLyrics(TrackInfo info, {bool retry = false}) async {
    final serial = ++_loadSerial;
    _lyricsState = LyricsState.loading;
    notifyListeners();
    try {
      final fetched = await provider.lyricsFor(info, retry: retry);
      if (serial != _loadSerial || _followedId != info.id) return;
      var lyrics = fetched;
      if (fetched.isUnsynced && fetched.estimatedDuration == null) {
        lyrics = Lyrics(lines: fetched.lines, source: fetched.source, estimatedDuration: _duration);
      }
      _lyrics = lyrics;
      _lyricsState = fetched.isInstrumental || fetched.timing != LyricTiming.none
          ? LyricsState.found
          : (fetched.lines.isEmpty ? LyricsState.notFound : LyricsState.plain);
    } catch (_) {
      if (serial != _loadSerial || _followedId != info.id) return;
      _lyricsState = LyricsState.unavailable;
    }
    notifyListeners();
  }

  Future<void> _loadArtwork(TrackInfo info) async {
    final source = _source;
    final reading = _reading;
    if (source == null || reading == null) return;
    final serial = ++_artSerial;
    final bytes = await source.artwork(reading);
    if (bytes == null || serial != _artSerial || _followedId != info.id) return;
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64, targetHeight: 64);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = frame.image.width, h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (data == null || serial != _artSerial || _followedId != info.id) return;
      _palettes = AlbumColors.palettesFromRgba(data.buffer.asUint8List(), w, h);
      _coverImage = bytes;
      notifyListeners();
    } catch (_) {
      // Undecodable art: keep the generated cover.
    }
  }

  /// Stops showing the player's song (the user picked something else, or following was turned off).
  void _leavePlayer() {
    if (_followedId != null) _dismissedId = _followedId;
    _followedId = null;
    _reading = null;
    _lastReadAt = null;
    _coverImage = null;
    _lyricsState = LyricsState.idle;
    _offset = 0;
    _clock.userOffset = 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    settings.removeListener(_settingsChanged);
    _source?.dispose();
    _stopwatch.stop();
    super.dispose();
  }
}
