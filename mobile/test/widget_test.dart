import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/lrclib.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/updater.dart';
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

Future<void> _pumpDesktop(WidgetTester tester, Widget app) async {
  await tester.binding.setSurfaceSize(const Size(1180, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(app);
  await tester.pump();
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
  AppSettings windowSettings() {
    final settings = AppSettings.memory()
      ..setPreviewAnimations(false)
      ..setReduceMotion(true)
      ..setOnboarded(true);
    addTearDown(settings.dispose);
    return settings;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openPanel(WidgetTester tester, String name) async {
    await tester.ensureVisible(find.byKey(Key('panel-$name')));
    await tester.pump();
    await tester.tap(find.byKey(Key('panel-$name')));
    await settle(tester);
  }

  Future<void> flip(WidgetTester tester, String key) async {
    await tester.tap(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Switch)));
    await tester.pump();
  }

  testWidgets('the window browses styles, selects and pins them, as on the Mac', (tester) async {
    final settings = windowSettings();
    final controller = _controller(settings);
    await _pumpDesktop(tester, LyricScreenApp(settings: settings, controller: controller));

    expect(find.byKey(const Key('window-stage')), findsOneWidget);
    expect(find.text('All styles'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('browsing-title'))).data, settings.style.title);

    await tester.tap(find.byKey(const Key('style-tile-ship')));
    await settle(tester);
    expect(tester.widget<Text>(find.byKey(const Key('browsing-title'))).data, 'Ship');
    expect(settings.style, isNot(StyleID.ship), reason: 'browsing does not select');

    await tester.tap(find.byKey(const Key('select-style')));
    await tester.pump();
    expect(settings.style, StyleID.ship);
    expect(find.text('Selected'), findsWidgets);

    final pinned = settings.pinned.contains(StyleID.ship);
    await tester.tap(find.byKey(const Key('pin-style')));
    await tester.pump();
    expect(settings.pinned.contains(StyleID.ship), !pinned);

    await _unmount(tester);
  });

  testWidgets('full screen lyrics: opens on the browsed style; keys change style, play and leave', (tester) async {
    final settings = windowSettings();
    final controller = _controller(settings);
    final windowCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('lyricscreen/window'), (call) async {
      windowCalls.add(call);
      return call.method == 'setFullScreen' ? call.arguments : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('lyricscreen/window'), null));
    settings.setFollowPlayers(false);
    await _pumpDesktop(tester, LyricScreenApp(settings: settings, controller: controller));

    await tester.tap(find.byKey(const Key('style-tile-fisheye')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('open-full-screen-button')));
    await settle(tester);
    expect(find.byType(FullScreenStage), findsOneWidget);
    String fsStyle() => tester.widget<Text>(find.byKey(const Key('full-screen-style'))).data!;
    expect(fsStyle(), 'Fisheye');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(fsStyle(), StyleID.values[StyleID.values.indexOf(StyleID.fisheye) + 1].title);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(fsStyle(), 'Fisheye');

    await tester.tap(find.byKey(const Key('use-style')));
    await tester.pump();
    expect(settings.style, StyleID.fisheye);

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
    expect(windowCalls.where((c) => c.method == 'setFullScreen').map((c) => c.arguments), [true, false]);

    await _unmount(tester);
  });

  testWidgets('panels change size, font, colors and performance', (tester) async {
    final settings = windowSettings();
    final controller = _controller(settings);
    await _pumpDesktop(tester, LyricScreenApp(settings: settings, controller: controller));

    await openPanel(tester, 'size');
    expect(find.text('Text Size'), findsOneWidget);
    await tester.drag(find.byKey(const Key('text-size-slider')), const Offset(60, 0));
    await tester.pump();
    expect(settings.textScale, greaterThan(1));
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(settings.textScale, 1);

    await openPanel(tester, 'font');
    await tester.tap(find.byKey(const Key('font-futura')));
    await tester.pump();
    expect(settings.font, LyricFontChoice.futura);

    await openPanel(tester, 'colors');
    await flip(tester, 'settings-match-album');
    expect(settings.matchAlbum, isFalse);
    await flip(tester, 'settings-match-album');
    expect(settings.matchAlbum, isTrue);
    await tester.tap(find.text('True B&W'));
    await tester.pump();
    expect(settings.colorMatch, ColorMatch.trueNeutrals);
    await tester.ensureVisible(find.byTooltip('Pure Black (#000000)').first);
    await tester.pump();
    await tester.tap(find.byTooltip('Pure Black (#000000)').first);
    await tester.pump();
    expect(settings.textColorHex, '#000000');
    await tester.ensureVisible(find.text('Reset Colors'));
    await tester.tap(find.text('Reset Colors'));
    await tester.pump();
    expect(settings.textColorHex, isNot('#000000'));

    await openPanel(tester, 'screen');
    await flip(tester, 'settings-keep-awake');
    expect(settings.keepAwake, isFalse);

    await openPanel(tester, 'performance');
    await tester.tap(find.text(FrameRateLimit.values.last.title));
    await tester.pump();
    expect(settings.frameRateLimit, FrameRateLimit.values.last);

    await _unmount(tester);
  });

  testWidgets('Live Lyrics finds a song on LRCLIB and plays it full screen', (tester) async {
    var attempts = 0;
    final api = _FakeApi((uri) async {
      if (uri.path == '/api/search') {
        attempts++;
        if (attempts == 1) throw const LyricsApiException('offline');
        return ApiResponse(200, jsonEncode([
          _record(id: 201, title: 'Search Song', artist: 'Fake Artist', hasWordSync: true, lyricsfile: _wordLyricsfile),
        ]));
      }
      return const ApiResponse(404, null);
    });
    final settings = windowSettings();
    final controller = _controller(settings, api: api);
    await _pumpDesktop(tester, LyricScreenApp(settings: settings, controller: controller));

    await openPanel(tester, 'lyrics');
    await tester.enterText(find.byKey(const Key('search-field')), 'Search');
    await tester.tap(find.byKey(const Key('search-submit')));
    await settle(tester);
    expect(find.textContaining('offline'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search-submit')));
    await settle(tester);
    expect(find.text('Search Song'), findsOneWidget);
    await tester.tap(find.text('Search Song'));
    await settle(tester);
    expect(controller.track.title, 'Search Song');
    expect(controller.lyrics.timing, LyricTiming.word);
    expect(find.byType(FullScreenStage), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('first launch walks through three steps, then the window', (tester) async {
    final settings = AppSettings.memory()
      ..setPreviewAnimations(false)
      ..setReduceMotion(true);
    addTearDown(settings.dispose);
    final controller = _controller(settings);
    await _pumpDesktop(tester, LyricScreenApp(settings: settings, controller: controller));

    expect(find.text('Lyrics across your screen'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-continue')));
    await settle(tester);
    expect(find.text('Connect your player'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-continue')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('onboarding-done')));
    await settle(tester);
    expect(settings.onboarded, isTrue);
    expect(find.text('Lyrics across your screen'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('the window fits a phone', (tester) async {
    final settings = windowSettings();
    final controller = _controller(settings);
    await _pumpPhone(tester, LyricScreenApp(settings: settings, controller: controller));
    expect(find.byKey(const Key('window-stage')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('all 41 styles render the timed sample without errors', (tester) async {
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

  test('the app version matches pubspec.yaml (the updater compares it with GitHub)', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(pubspec);
    expect(match?.group(1), kLyricScreenVersion);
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
