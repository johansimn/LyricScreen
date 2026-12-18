import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/lrclib.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/style_catalog.dart';
import 'package:lyricscreen_mobile/main.dart';
import 'package:lyricscreen_mobile/state/lyric_controller.dart';
import 'package:lyricscreen_mobile/ui/full_screen_stage.dart';
import 'package:lyricscreen_mobile/ui/lyric_stage.dart';
import 'package:material_ui/material_ui.dart';

class _FakeApi implements LyricsApi {
  _FakeApi(this.handler);
  final Future<ApiResponse> Function(Uri uri) handler;
  final List<Uri> requests = [];

  @override
  Future<ApiResponse> get(Uri uri) {
    requests.add(uri);
    return handler(uri);
  }
}

const _wordLyricsfile = '''
lines:
  - text: Search Song
    start_ms: 10000
    words:
      - text: Search
        start_ms: 10000
      - text: Song
        start_ms: 10500
''';

Map<String, dynamic> _record({
  required int id,
  required String title,
  String artist = 'Artist',
  String album = 'Album',
  double duration = 205,
  bool instrumental = false,
  bool? hasWordSync,
  String? syncedLyrics,
  String? lyricsfile,
  String? plainLyrics,
}) =>
    {
      'id': id,
      'trackName': title,
      'artistName': artist,
      'albumName': album,
      'duration': duration,
      'instrumental': instrumental,
      'hasWordSync': hasWordSync,
      'syncedLyrics': syncedLyrics,
      'lyricsfile': lyricsfile,
      'plainLyrics': plainLyrics,
    };

LyricController _controller(AppSettings settings, {LyricsApi? api}) {
  final dir = Directory.systemTemp.createTempSync('lyricscreen_mobile_test_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final controller = LyricController(
    settings: settings,
    provider: LyricsProvider(api: api, cachePath: dir.path),
    hostClock: () => 0,
    loop: false,
  );
  addTearDown(controller.dispose);
  return controller;
}

Future<void> _pumpPhone(WidgetTester tester, Widget app) async {
  await tester.binding.setSurfaceSize(const Size(412, 915));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(app);
  await tester.pump();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('live screen reveals words, plays the demo and switches palettes', (tester) async {
    final settings = AppSettings.memory()..setPreviewAnimations(false);
    addTearDown(settings.dispose);
    final controller = _controller(settings);
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));

    expect(find.text('Midnight Navy'), findsWidgets);
    expect(find.byKey(const Key('live-stage')), findsOneWidget);

    controller.setTimeForTest(4.95);
    await tester.pump();
    final activeFinder = find.byKey(const Key('live-word-1-1-active'));
    expect(activeFinder, findsOneWidget);
    expect(tester.widget<Text>(activeFinder).data, 'how');
    final active = tester.widget<Text>(activeFinder);
    final unlit = tester.widget<Text>(find.byKey(const Key('live-word-1-2')));
    expect(active.style?.color, isNotNull);
    expect(active.style?.color, isNot(unlit.style?.color));

    await tester.tap(find.byKey(const Key('play-button')));
    await tester.pump();
    expect(controller.playing, isTrue);
    await tester.tap(find.byKey(const Key('play-button')));
    await tester.pump();
    expect(controller.playing, isFalse);

    await tester.tap(find.byKey(const Key('live-true-match')));
    await tester.pump();
    expect(settings.colorMatch, ColorMatch.trueMatch);
    await tester.tap(find.byKey(const Key('live-album-switch')));
    await tester.pump();
    expect(settings.matchAlbum, isFalse);

    final demoChip = find.byKey(const Key('demo-track-demo-dark-olive'));
    await tester.ensureVisible(demoChip);
    await tester.pump();
    await tester.tap(demoChip);
    await tester.pump();
    expect(controller.track.id, 'demo-dark-olive');
    expect(find.text('Olive Hours'), findsWidgets);

    await _unmount(tester);
  });

  testWidgets('full screen lyrics: keys change style, play and leave, as on the Mac', (tester) async {
    final settings = AppSettings.memory()
      ..setPreviewAnimations(false)
      ..setReduceMotion(true);
    addTearDown(settings.dispose);
    final controller = _controller(settings);
    final windowCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('lyricscreen/window'), (call) async {
      windowCalls.add(call);
      return call.method == 'setFullScreen' ? call.arguments : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('lyricscreen/window'), null));
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));

    expect(find.byKey(const Key('open-full-screen-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-full-screen-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FullScreenStage), findsOneWidget);
    expect(find.byKey(const Key('exit-full-screen')), findsOneWidget);

    final before = settings.style;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(settings.style, isNot(before));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(settings.style, before);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(controller.playing, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(controller.playing, isFalse);

    // The controls fade after 2.8 s of stillness.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const Key('exit-full-screen')), matching: find.byType(AnimatedOpacity))).opacity, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FullScreenStage), findsNothing);
    expect(find.byKey(const Key('live-stage')), findsOneWidget);
    expect(
      windowCalls.where((c) => c.method == 'setFullScreen').map((c) => c.arguments),
      [true, false],
    );

    await _unmount(tester);
  });

  testWidgets('styles gallery and settings panels update settings', (tester) async {
    final settings = AppSettings.memory()
      ..setPreviewAnimations(false)
      ..setReduceMotion(true);
    addTearDown(settings.dispose);
    final controller = _controller(settings);
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));

    await tester.tap(find.byKey(const Key('nav-styles')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('All (40)'), findsOneWidget);
    expect(find.byKey(const Key('style-tile-ship')), findsOneWidget);

    await tester.tap(find.byKey(const Key('style-tile-ship')));
    await tester.pump();
    expect(settings.style, StyleID.ship);
    expect(find.text('Ship'), findsWidgets);

    await tester.tap(find.byKey(const Key('family-filter-kineticType')));
    await tester.pump();
    expect(find.byKey(const Key('style-tile-ship')), findsOneWidget);
    expect(find.byKey(const Key('style-tile-aurora')), findsNothing);

    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Settings'), findsWidgets);

    await tester.tap(find.byKey(const Key('settings-match-album')));
    await tester.pump();
    expect(settings.matchAlbum, isFalse);
    await tester.tap(find.byKey(const Key('settings-match-album')));
    await tester.pump();
    expect(settings.matchAlbum, isTrue);

    final paletteTile = find.byKey(const Key('settings-palette-trueMatch'));
    await tester.scrollUntilVisible(
      paletteTile,
      160,
      scrollable: find.descendant(of: find.byKey(const Key('settings-scroll')), matching: find.byType(Scrollable)),
    );
    await tester.ensureVisible(paletteTile);
    await tester.pump();
    await tester.tap(paletteTile);
    await tester.pump();
    expect(settings.colorMatch, ColorMatch.trueMatch);

    final fontChip = find.byKey(const Key('settings-font-futura'));
    await tester.scrollUntilVisible(
      fontChip,
      160,
      scrollable: find.descendant(of: find.byKey(const Key('settings-scroll')), matching: find.byType(Scrollable)),
    );
    await tester.tap(fontChip);
    await tester.pump();
    expect(settings.font, LyricFontChoice.futura);

    final swatch = find.byKey(const Key('settings-highlight-#BF5AF2'));
    await tester.drag(find.byKey(const Key('settings-scroll')), const Offset(0, 900));
    await tester.pump();
    await tester.ensureVisible(swatch);
    await tester.pump();
    await tester.tap(swatch);
    await tester.pump();
    expect(settings.highlightColorHex, '#BF5AF2');

    final reset = find.byKey(const Key('settings-reset-colors'));
    await tester.ensureVisible(reset);
    await tester.pump();
    await tester.tap(reset);
    await tester.pump();
    expect(settings.highlightColorHex, '#FFD60A');

    await _unmount(tester);
  });

  testWidgets('search loads LRCLIB results and opens one on the live stage', (tester) async {
    final api = _FakeApi((uri) async {
      if (uri.path == '/api/search') {
        expect(uri.queryParameters['q'], 'Search');
        return ApiResponse(200, jsonEncode([
          _record(id: 201, title: 'Search Song', artist: 'Fake Artist', hasWordSync: true, lyricsfile: _wordLyricsfile),
          _record(id: 202, title: 'Quiet Track', artist: 'Fake Artist', instrumental: true, duration: 92),
        ]));
      }
      return const ApiResponse(404, null);
    });
    final settings = AppSettings.memory()..setPreviewAnimations(false);
    addTearDown(settings.dispose);
    final controller = _controller(settings, api: api);
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));

    await tester.tap(find.byKey(const Key('nav-search')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('search-field')), 'Search');
    await tester.tap(find.byKey(const Key('search-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('search-result-201')), findsOneWidget);
    expect(find.byKey(const Key('search-result-202')), findsOneWidget);
    expect(find.text('Search Song'), findsOneWidget);
    expect(find.text('Word sync'), findsOneWidget);
    expect(find.text('Instrumental'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-result-201')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.track.title, 'Search Song');
    expect(controller.lyrics.timing, LyricTiming.word);
    expect(find.byKey(const Key('live-stage')), findsOneWidget);
    expect(find.text('Search Song'), findsWidgets);

    await _unmount(tester);
  });

  testWidgets('search shows an error and retries cleanly', (tester) async {
    var attempts = 0;
    final api = _FakeApi((uri) async {
      attempts++;
      if (attempts == 1) throw const LyricsApiException('offline');
      return ApiResponse(200, jsonEncode([
        _record(id: 301, title: 'Recovered Song', syncedLyrics: '[00:01.00]Hello there'),
      ]));
    });
    final settings = AppSettings.memory()..setPreviewAnimations(false);
    addTearDown(settings.dispose);
    final controller = _controller(settings, api: api);
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));

    await tester.tap(find.byKey(const Key('nav-search')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('search-field')), 'Lost');
    await tester.tap(find.byKey(const Key('search-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-error')), findsOneWidget);
    expect(find.textContaining('offline'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-retry')));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byKey(const Key('search-result-301')), findsOneWidget);
    expect(find.byKey(const Key('search-error')), findsNothing);

    await _unmount(tester);
  });

  testWidgets('all 40 styles render the timed sample without errors', (tester) async {
    final settings = AppSettings.memory()..setPreviewAnimations(false);
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final style in StyleID.values) {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              height: 560,
              child: LyricStage(
                style: style,
                lyrics: StyleSample.lyrics,
                time: 4.95,
                colors: palette.lyrics,
                albumBackground: palette.background,
                settings: settings,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: style.title);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings exposes True Whites & Blacks and pure black swatch', (tester) async {
    final settings = AppSettings.memory()..setPreviewAnimations(false);
    addTearDown(settings.dispose);
    final controller = _controller(settings);
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));

    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final neutralTile = find.byKey(const Key('settings-palette-trueNeutrals'));
    await tester.scrollUntilVisible(
      neutralTile,
      160,
      scrollable: find.descendant(of: find.byKey(const Key('settings-scroll')), matching: find.byType(Scrollable)),
    );
    await tester.ensureVisible(neutralTile);
    await tester.pump();
    await tester.tap(neutralTile);
    await tester.pump();
    expect(settings.colorMatch, ColorMatch.trueNeutrals);
    expect(find.byKey(const Key('settings-palette-trueNeutrals')), findsOneWidget);

    await tester.drag(find.byKey(const Key('settings-scroll')), const Offset(0, 1200));
    await tester.pump();
    final blackSwatch = find.byKey(const Key('settings-text-#000000'));
    await tester.scrollUntilVisible(
      blackSwatch,
      120,
      scrollable: find.descendant(of: find.byKey(const Key('settings-scroll')), matching: find.byType(Scrollable)),
    );
    await tester.ensureVisible(blackSwatch);
    await tester.pump();
    await tester.tap(blackSwatch);
    await tester.pump();
    expect(settings.textColorHex, '#000000');

    await _unmount(tester);
  });

  testWidgets('settings persist to disk and reload', (tester) async {
    final dir = Directory.systemTemp.createTempSync('lyricscreen_settings_test_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final path = '${dir.path}/settings.json';
    final first = AppSettings(settingsPath: path);
    first.setStyle(StyleID.aurora);
    first.setColorMatch(ColorMatch.trueMatch);
    first.setMatchAlbum(false);
    first.setTextScale(1.25);
    first.setFont(LyricFontChoice.didot);
    first.setTextColorHex('#BF5AF2');
    first.setQuality(PlaybackQuality.maximum);
    first.togglePin(StyleID.ship);

    final second = AppSettings(settingsPath: path);
    expect(second.style, StyleID.aurora);
    expect(second.colorMatch, ColorMatch.trueMatch);
    expect(second.matchAlbum, isFalse);
    expect(second.textScale, closeTo(1.25, 1e-9));
    expect(second.font, LyricFontChoice.didot);
    expect(second.textColorHex, '#BF5AF2');
    expect(second.quality, PlaybackQuality.maximum);
    expect(second.pinned, contains(StyleID.ship));
    first.dispose();
    second.dispose();
  });
}
