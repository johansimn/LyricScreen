import 'package:flutter/foundation.dart';

import '../core/album_colors.dart';
import '../core/demo_content.dart';
import '../core/lrclib.dart';
import '../core/models.dart';
import '../core/palette_fixtures.dart';
import '../core/playback_clock.dart';
import '../core/settings.dart';

/// Owns the current demo/search track, its lyrics, album palette and song clock.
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
    if (_playing && _duration > 0 && t >= _duration) {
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
    final now = nowHost();
    final p = position.clamp(0.0, _duration <= 0 ? 0.0 : _duration).toDouble();
    _clock.seek(p, host: now, playing: _playing);
    final resumed = _guard.publish(_clock, now);
    _time = resumed;
    _atEnd = false;
    notifyListeners();
  }

  void loadDemoTrack(DemoTrack demo) {
    _current = demo;
    _lyrics = StyleSample.lyrics;
    _palettes = demo.palettes;
    _cover = demo.fixture;
    _duration = demo.track.duration;
    _resetClock(nowHost());
  }

  /// Loads lyrics fetched from LRCLIB and switches the live player to that track.
  void useFetchedTrack(TrackInfo info, Lyrics fetched) {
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

  @override
  void dispose() {
    _stopwatch.stop();
    super.dispose();
  }
}
