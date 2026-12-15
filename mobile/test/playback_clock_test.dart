import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/playback_clock.dart';

void main() {
  group('PlaybackAnchor', () {
    test('maps between host time and song time while playing and slewing', () {
      const anchor = PlaybackAnchor(
        songTime: 10,
        hostTime: 100,
        rate: 1,
        slewRate: 1.1,
        slewEnd: 102,
      );
      expect(anchor.songTimeAt(101), closeTo(11.1, 1e-9));
      expect(anchor.songTimeAt(103), closeTo(13.2, 1e-9));
      expect(anchor.hostTimeForSong(11.1), closeTo(101, 1e-9));
      expect(anchor.hostTimeForSong(12.2), closeTo(102, 1e-9));
      expect(anchor.hostTimeForSong(13.2), closeTo(103, 1e-9));
      expect(anchor.settledSongTimeAt(101), closeTo(11.2, 1e-9));
    });

    test('paused anchors do not move', () {
      const anchor = PlaybackAnchor(songTime: 5, hostTime: 10, rate: 0);
      expect(anchor.songTimeAt(99), 5);
      expect(anchor.hostTimeForSong(6), isNull);
    });

    test('hold slew stands still until it ends', () {
      const anchor = PlaybackAnchor(songTime: 4, hostTime: 10, rate: 1, slewRate: 0, slewEnd: 11);
      expect(anchor.songTimeAt(10.5), 4);
      expect(anchor.songTimeAt(12), 5);
      expect(anchor.hostTimeForSong(4.5), 11.5);
    });
  });

  group('PlaybackClock', () {
    test('ignores jitter inside the dead band and starts from the first reading', () {
      final clock = PlaybackClock();
      expect(clock.ingest(10, playing: true, host: 100), ClockUpdate.snapped);
      final at100 = clock.songTimeAt(100);
      expect(at100, closeTo(10.025, 1e-9));
      // A tiny error inside the dead band leaves the clock unchanged.
      expect(clock.ingest(10.205, playing: true, host: 100.2, now: 100.2), ClockUpdate.unchanged);
      expect(clock.anchor.hostTime, 100);
      // Another unchanged jitter reading.
      expect(clock.ingest(10.405, playing: true, host: 100.4, now: 100.4), ClockUpdate.unchanged);
      expect(clock.songTimeAt(100.4), closeTo(10.425, 1e-9));
    });

    test('requires confirmation for a small drift, then slews without going backwards', () {
      final clock = PlaybackClock();
      clock.ingest(10, playing: true, host: 100);
      final first = clock.ingest(11.1, playing: true, host: 101, now: 101);
      expect(first, ClockUpdate.pending);
      final second = clock.ingest(11.6, playing: true, host: 101.5, now: 101.5);
      expect(second, ClockUpdate.slewing);
      var previous = clock.songTimeAt(100);
      for (var h = 100.0; h <= 106.0; h += 0.05) {
        final t = clock.songTimeAt(h);
        expect(t, greaterThanOrEqualTo(previous - 1e-12));
        previous = t;
      }
    });

    test('snaps on a confirmed seek and pauses cleanly', () {
      final clock = PlaybackClock();
      clock.ingest(10, playing: true, host: 100);
      expect(clock.ingest(40, playing: true, host: 101), ClockUpdate.needsConfirmation);
      final snapped = clock.ingest(40, playing: true, host: 101.5, now: 101.5);
      expect(snapped, ClockUpdate.snapped);
      expect(clock.rawSongTimeAt(101.5), closeTo(40, 1e-9));
      expect(clock.ingest(40, playing: false, host: 102, now: 102), ClockUpdate.stopped);
      final frozen = clock.songTimeAt(105);
      expect(clock.isRunning, isFalse);
      expect(clock.songTimeAt(105), frozen);
      // Resuming from the frozen position keeps moving forward.
      final resumed = clock.ingest(40, playing: true, host: 106, now: 106);
      expect(resumed, ClockUpdate.started);
      expect(clock.songTimeAt(106.5), greaterThan(frozen));
    });

    test('applies user, latency and perceptual offsets', () {
      final clock = PlaybackClock();
      clock.ingest(20, playing: true, host: 50);
      clock.userOffset = 0.2;
      clock.outputLatency = 0.15;
      expect(clock.songTimeAt(50), closeTo(20 + 0.2 - 0.15 + 0.025, 1e-9));
      expect(clock.rawSongTimeAt(50), closeTo(20, 1e-9));
    });

    test('eases audio-sync corrections in over multiple seconds', () {
      final clock = PlaybackClock();
      clock.ingest(10, playing: true, host: 100);
      clock.setSyncOffset(0.5, now: 100);
      expect(clock.syncTarget, 0.5);
      expect(clock.syncOffsetAt(100), 0);
      expect(clock.syncOffsetAt(102.5), closeTo(0.25, 0.02));
      expect(clock.syncOffsetAt(106), closeTo(0.5, 1e-9));
      clock.setSyncOffset(0.5, now: 106);
      expect(clock.syncOffsetAt(107), 0.5);
      expect(clock.hostTimeForStyleTime(11.025), isNotNull);
    });

    test('frame guard never publishes backwards within one epoch', () {
      final clock = PlaybackClock();
      clock.ingest(10, playing: true, host: 100);
      final guard = FrameTimeGuard();
      final first = guard.publish(clock, 101.1);
      expect(first, closeTo(11.125, 1e-9));
      // Publishing an earlier host time in the same epoch must not go backwards.
      final second = guard.publish(clock, 100.9);
      expect(second, closeTo(first, 1e-9));
    });
  });
}
