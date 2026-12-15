import 'album_colors.dart';
import 'models.dart';
import 'palette_fixtures.dart';

/// The same timed sample text the macOS app uses for style previews and onboarding.
class StyleSample {
  static const double length = 32.0;

  static const List<(double, List<(String, double)>)> _script = [
    (0.6, [('Style', 0.0), ('preview', 0.65)]),
    (4.4, [('See', 0.0), ('how', 0.5), ('the', 1.05), ('words', 1.7), ('move', 2.2)]),
    (8.2, [('Try', 0.0), ('another', 0.65), ('font', 1.55)]),
    (11.6, [('Choose', 0.0), ('a', 0.6), ('highlight', 1.0), ('color', 2.05)]),
    (15.4, [('Sample', 0.0), ('text', 0.65)]),
    (17.8, [('Adjust', 0.0), ('the', 0.65), ('text', 1.05), ('size', 1.6)]),
    (20.8, [('Pick', 0.0), ('a', 0.5), ('style', 0.8), ('for', 1.25), ('your', 1.6), ('lock', 1.85), ('screen', 2.25)]),
    (24.6, [('Pin', 0.0), ('your', 0.55), ('favorite', 1.0), ('styles', 1.95)]),
    (28.2, [('Open', 0.0), ('full', 0.65), ('screen', 1.2), ('for', 1.8), ('live', 2.1), ('lyrics', 2.5)]),
  ];

  static final Lyrics lyrics = _build();

  static Lyrics _build() {
    final lines = <LyricLine>[];
    for (var i = 0; i < _script.length; i++) {
      final (start, words) = _script[i];
      final next = i + 1 < _script.length ? _script[i + 1].$1 : length + _script.first.$1;
      final timed = <LyricWord>[];
      for (var j = 0; j < words.length; j++) {
        final s = start + words[j].$2;
        final e = j + 1 < words.length ? start + words[j + 1].$2 - 0.04 : (s + 0.7 < next - 0.1 ? s + 0.7 : next - 0.1);
        timed.add(LyricWord(text: words[j].$1 + (j + 1 < words.length ? ' ' : ''), start: s, end: e));
      }
      lines.add(LyricLine(
        start: start,
        end: next,
        text: words.map((w) => w.$1).join(' '),
        words: timed,
        timing: LineTiming.source,
      ));
    }
    return Lyrics(lines: lines, source: 'Style preview');
  }

  static double timeAt(double seconds) {
    final t = seconds % length;
    return t < 0 ? t + length : t;
  }
}

/// A built-in demo track with generated cover art and a precomputed palette.
class DemoTrack {
  DemoTrack({required this.track, required this.fixture});

  final TrackInfo track;
  final PaletteFixture fixture;
  late final AlbumPalettes palettes = AlbumColors.palettesFromRgba(
    fixture.rgbaBytes(size: fixture.width),
    fixture.width,
    fixture.height,
  );
}

final List<DemoTrack> demoTracks = [
  DemoTrack(
    track: const TrackInfo(
      id: 'demo-dark-navy',
      title: 'Midnight Navy',
      artist: 'LyricScreen Demo',
      album: 'Dark Covers',
      duration: 32,
    ),
    fixture: demoFixtureByName('darkNavy')!,
  ),
  DemoTrack(
    track: const TrackInfo(
      id: 'demo-dark-olive',
      title: 'Olive Hours',
      artist: 'LyricScreen Demo',
      album: 'Warm Covers',
      duration: 32,
    ),
    fixture: demoFixtureByName('darkOlive')!,
  ),
  DemoTrack(
    track: const TrackInfo(
      id: 'demo-white-portrait',
      title: 'White Portrait',
      artist: 'LyricScreen Demo',
      album: 'Mostly White Covers',
      duration: 32,
    ),
    fixture: demoFixtureByName('whitePortrait')!,
  ),
  DemoTrack(
    track: const TrackInfo(
      id: 'demo-bright-aqua',
      title: 'Bright Aqua',
      artist: 'LyricScreen Demo',
      album: 'Bright Covers',
      duration: 32,
    ),
    fixture: demoFixtureByName('brightAqua')!,
  ),
];
