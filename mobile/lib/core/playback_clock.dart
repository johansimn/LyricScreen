import 'dart:math' as math;

/// Song position as a piecewise-linear function of host time.
/// While slewing, the rate is slightly off 1 until `slewEnd`, then exactly 1 again. A slew rate of 0
/// is a hold: song time stands still until `slewEnd` (used instead of stepping backwards).
class PlaybackAnchor {
  const PlaybackAnchor({
    this.songTime = 0,
    this.hostTime = 0,
    this.rate = 0,
    this.slewRate = 0,
    this.slewEnd = 0,
  });

  final double songTime;
  final double hostTime;
  final double rate; // 0 = paused
  final double slewRate;
  final double slewEnd;

  double songTimeAt(double h) {
    if (rate == 0) return songTime;
    if (h <= slewEnd) return songTime + (h - hostTime) * slewRate;
    final atSlewEnd = songTime + math.max(slewEnd - hostTime, 0) * slewRate;
    return atSlewEnd + (h - math.max(slewEnd, hostTime)) * rate;
  }

  /// Host time at which the song reaches [s], or null when paused / unreachable.
  double? hostTimeForSong(double s) {
    if (rate <= 0) return null;
    if (slewEnd > hostTime) {
      final atSlewEnd = songTimeAt(slewEnd);
      if (s <= atSlewEnd) {
        if (slewRate <= 0) return s <= songTime ? hostTime : slewEnd;
        return hostTime + (s - songTime) / slewRate;
      }
      return slewEnd + (s - atSlewEnd) / rate;
    }
    return hostTime + (s - songTime) / rate;
  }

  /// The line (rate 1) this anchor converges to once its slew is over, evaluated at [h].
  double settledSongTimeAt(double h) {
    if (rate == 0 || slewEnd <= h) return songTimeAt(h);
    return songTimeAt(slewEnd) - (slewEnd - h) * rate;
  }
}

enum ClockUpdate { unchanged, pending, needsConfirmation, slewing, started, stopped, snapped }

/// A slewed, jitter-resistant playback clock for the mobile app.
///
/// Mirrors LyricScreen's Swift clock design in a compact pure-Dart form:
/// - a dead band absorbs player polling jitter;
/// - an out-of-band reading needs confirmation before moving the clock;
/// - small corrections are slewed (never jump or go backwards);
/// - seeks and track changes snap;
/// - audio-sync corrections ease in smoothly.
class PlaybackClock {
  PlaybackClock({this.perceptualLead = 0.025});

  PlaybackAnchor _anchor = const PlaybackAnchor();
  PlaybackAnchor get anchor => _anchor;

  double userOffset = 0;
  double outputLatency = 0;
  double perceptualLead;

  int epoch = 0;
  bool _hasReading = false;
  ({double error, double host, bool seek})? _suspect;
  double _lastHost = double.negativeInfinity;
  double _pausedPosition = 0;

  static const double deadBand = 0.030;
  static const double snapForward = 0.30;
  static const double holdLimit = 0.70;

  ({double from, double to, double start, double duration}) _sync =
      (from: 0, to: 0, start: 0, duration: 0);

  double get syncTarget => _sync.to;

  bool get isRunning => _anchor.rate != 0;

  double syncOffsetAt(double host) {
    final s = _sync;
    if (s.duration <= 0 || host >= s.start + s.duration) return s.to;
    if (host <= s.start) return s.from;
    final x = (host - s.start) / s.duration;
    return s.from + (s.to - s.from) * x * x * (3 - 2 * x);
  }

  void setSyncOffset(double value, {bool immediate = false, required double now}) {
    if (!immediate && (value - _sync.to).abs() <= 0.004) return;
    final current = syncOffsetAt(now);
    if (immediate || !isRunning) {
      _sync = (from: value, to: value, start: now, duration: 0);
    } else {
      _sync = (
        from: current,
        to: value,
        start: now,
        duration: math.max(0.3, (value - current).abs() / 0.10),
      );
    }
  }

  double get displayOffset => userOffset - outputLatency + perceptualLead + _sync.to;

  double songTimeAt(double host) =>
      _anchor.songTimeAt(host) + userOffset - outputLatency + perceptualLead + syncOffsetAt(host);

  double rawSongTimeAt(double host) => _anchor.songTimeAt(host);

  /// The host time a style time is reached; while an audio-sync correction eases in, the earlier
  /// of the two ends (waking early just re-evaluates).
  double? hostTimeForStyleTime(double t) {
    final base = userOffset - outputLatency + perceptualLead;
    final a = _anchor.hostTimeForSong(t - base - _sync.to);
    if (_sync.duration <= 0 || _sync.from == _sync.to) return a;
    final b = _anchor.hostTimeForSong(t - base - _sync.from);
    if (a != null && b != null) return math.min(a, b);
    return a ?? b;
  }

  static PlaybackAnchor _correcting(double position, double offset, double host) {
    final limit = offset.abs() > 0.15 ? 0.12 : 0.04;
    final correction = (offset.abs() / 3).clamp(0.01, limit);
    return PlaybackAnchor(
      songTime: position,
      hostTime: host,
      rate: 1,
      slewRate: offset < 0 ? 1 - correction : 1 + correction,
      slewEnd: host + offset.abs() / correction,
    );
  }

  /// Feeds one player position reading (a poll from the OS media session or the demo player).
  ClockUpdate ingest(
    double position, {
    required bool playing,
    required double host,
    double uncertainty = 0.01,
    double? now,
    bool forceSnap = false,
  }) {
    if (!position.isFinite || position < 0 || !host.isFinite || (host <= _lastHost && !forceSnap)) {
      return ClockUpdate.unchanged;
    }
    _lastHost = host;
    final at = math.max(now ?? host, host);
    final wasPlaying = _anchor.rate != 0;

    ClockUpdate snap(ClockUpdate result) {
      _anchor = PlaybackAnchor(
        songTime: position,
        hostTime: host,
        rate: playing ? 1 : 0,
        slewRate: 1,
        slewEnd: host,
      );
      _suspect = null;
      _hasReading = true;
      if (!playing) _pausedPosition = position;
      epoch++;
      return result;
    }

    if (!_hasReading || forceSnap) return snap(ClockUpdate.snapped);

    if (!playing) {
      final shown = _anchor.songTimeAt(at);
      final ahead = shown - position;
      if (wasPlaying) {
        _suspect = null;
        _pausedPosition = position;
        if (ahead < -0.05 || ahead > holdLimit) return snap(ClockUpdate.stopped);
        _anchor = PlaybackAnchor(songTime: math.max(shown, position), hostTime: at, rate: 0);
        return ClockUpdate.stopped;
      }
      final delta = position - _pausedPosition;
      if (delta.abs() <= deadBand + uncertainty) {
        _suspect = null;
        return ClockUpdate.unchanged;
      }
      final prior = _suspect;
      if (prior != null && host - prior.host < 3 && (prior.error > 0) == (delta > 0)) {
        if ((prior.error - delta).abs() <= 0.06) return snap(ClockUpdate.snapped);
      }
      _suspect = (error: delta, host: host, seek: true);
      return ClockUpdate.needsConfirmation;
    }

    if (!wasPlaying) {
      _suspect = null;
      final frozen = _anchor.songTime;
      final target = math.max(frozen, position + at - host);
      final ahead = frozen - target;
      if (ahead < -0.12 - uncertainty || ahead > holdLimit) return snap(ClockUpdate.started);
      _anchor = _correcting(frozen, -ahead, at);
      return ClockUpdate.started;
    }

    final settled = _anchor.settledSongTimeAt(host);
    final rawError = position - settled;
    final band = deadBand + uncertainty;
    if (rawError.abs() <= band) {
      _suspect = null;
      return ClockUpdate.unchanged;
    }
    final seekish = rawError > snapForward || rawError < -holdLimit;
    final reading = (error: rawError, host: host, seek: seekish);
    final prior = _suspect;
    if (prior == null ||
        host - prior.host >= 3 ||
        (prior.error > 0) != (rawError > 0) ||
        prior.seek != seekish) {
      _suspect = reading;
      return seekish ? ClockUpdate.needsConfirmation : ClockUpdate.pending;
    }
    if (seekish) {
      final tolerance = math.max(0.18, prior.error.abs() + uncertainty + deadBand);
      if ((prior.error - rawError).abs() <= tolerance) return snap(ClockUpdate.snapped);
      _suspect = reading;
      return ClockUpdate.needsConfirmation;
    }
    _suspect = null;
    final act = prior.error.abs() < rawError.abs() ? prior.error : rawError;
    final current = _anchor.songTimeAt(at);
    final target = _anchor.settledSongTimeAt(at) + act;
    _anchor = _correcting(current, target - current, at);
    return ClockUpdate.slewing;
  }

  /// Pins the clock for previews and widget tests.
  void pin(double time, {required double now}) {
    _anchor = PlaybackAnchor(songTime: time, hostTime: now, rate: 0, slewRate: 1, slewEnd: now);
    _hasReading = true;
    epoch++;
  }

  /// Starts or pauses the anchor directly from a precise local ticker (the demo player).
  void play({required double position, required double now}) {
    _anchor = PlaybackAnchor(songTime: position, hostTime: now, rate: 1, slewRate: 1, slewEnd: now);
    _hasReading = true;
    epoch++;
  }

  void pause({required double host}) {
    final frozen = _anchor.songTimeAt(host);
    _anchor = PlaybackAnchor(songTime: frozen, hostTime: host, rate: 0, slewRate: 1, slewEnd: host);
    _pausedPosition = frozen;
  }

  void seek(double position, {required double host, bool playing = true}) {
    _anchor = PlaybackAnchor(
      songTime: position,
      hostTime: host,
      rate: playing ? 1 : 0,
      slewRate: 1,
      slewEnd: host,
    );
    _pausedPosition = position;
    _hasReading = true;
    epoch++;
  }
}

/// Frame time that never goes backwards inside one clock epoch; mirrors Swift `FrameTime`.
class FrameTimeGuard {
  double t = 0;
  int _epoch = -1;
  double _offset = double.nan;

  double publish(PlaybackClock clock, double host) {
    var v = clock.songTimeAt(host);
    if (clock.epoch == _epoch && clock.displayOffset == _offset && v < t) v = t;
    _epoch = clock.epoch;
    _offset = clock.displayOffset;
    t = v;
    return t;
  }
}
