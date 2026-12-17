import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/settings.dart';

void main() {
  test('new installs default to max quality, infinite fps and native resolution', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);

    expect(settings.quality, PlaybackQuality.maximum);
    expect(settings.frameRateLimit, FrameRateLimit.infinite);
    expect(settings.resolution, RenderResolution.native);
    expect(settings.frameRateLimit.fps, isNull);
    expect(settings.frameRateLimit.frameInterval, isNull);
  });

  test('frame rate presets match the Mac labels and deliver at fixed intervals', () {
    expect(FrameRateLimit.values.map((r) => r.title).toList(), [
      '30 fps',
      '60 fps',
      '75 fps',
      '90 fps',
      '100 fps',
      '120 fps',
      '144 fps',
      '165 fps',
      '180 fps',
      '240 fps',
      '360 fps',
      '480 fps',
      'Infinite',
    ]);
    expect(FrameRateLimit.fps30.frameInterval, const Duration(microseconds: 33333));
    expect(FrameRateLimit.fps60.frameInterval, const Duration(microseconds: 16667));
    expect(FrameRateLimit.fps100.frameInterval, const Duration(microseconds: 10000));
    expect(FrameRateLimit.fps120.frameInterval, const Duration(microseconds: 8333));
    expect(FrameRateLimit.fromStorage('144'), FrameRateLimit.fps144);
    expect(FrameRateLimit.fromStorage('infinite'), FrameRateLimit.infinite);
    expect(FrameRateLimit.fromStorage('unknown'), FrameRateLimit.infinite);
  });

  test('resolution presets scale the stage around the display resolution', () {
    expect(RenderResolution.values.map((r) => r.title).toList(), [
      'Display (Native)',
      '360p',
      '480p',
      '720p',
      '1080p',
      '2K',
      '4K',
      '5K',
      '6K',
      '8K',
    ]);
    expect(RenderResolution.k4.pixelSize, '3840 × 2160');
    expect(RenderResolution.k8.longEdge, 7680);
    expect(RenderResolution.native.layoutFactor(width: 1920, height: 1080, devicePixelRatio: 2), 1.0);
    expect(RenderResolution.k4.layoutFactor(width: 1920, height: 1080, devicePixelRatio: 1), closeTo(2.0, 1e-9));
    expect(RenderResolution.k8.layoutFactor(width: 1920, height: 1080, devicePixelRatio: 1), closeTo(4.0, 1e-9));
    expect(RenderResolution.p360.layoutFactor(width: 1920, height: 1080, devicePixelRatio: 1), closeTo(640 / 1920, 1e-9));
    expect(RenderResolution.fromName('4k'), RenderResolution.k4);
    expect(RenderResolution.fromName('missing'), RenderResolution.native);
  });

  test('manual color match uses the picked colors and a derived backdrop', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    settings.setColorMatch(ColorMatch.manual);
    settings.setTextColorHex('#FFFFFF');
    settings.setHighlightColorHex('#BF5AF2');
    settings.setSecondaryColorHex('#0A84FF');

    expect(settings.usesManualColors, isTrue);
    final colors = settings.colorsFor(null);
    expect(colors.text.hex, '#FFFFFF');
    expect(colors.highlight.hex, '#BF5AF2');
    expect(colors.secondary.hex, '#0A84FF');
    expect(settings.backdropFor(null), isNotNull);
    expect(settings.colorsFor(settings.manualPalette).highlight.hex, '#BF5AF2');

    // Album matching off still uses manual colors but keeps the style backdrop.
    settings.setMatchAlbum(false);
    expect(settings.colorsFor(null).highlight.hex, '#BF5AF2');
    expect(settings.backdropFor(null), isNull);
  });

  test('manual color match, frame rate and resolution persist to disk', () {
    final dir = Directory.systemTemp.createTempSync('lyricscreen_presets_test_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final path = '${dir.path}/settings.json';

    final first = AppSettings(settingsPath: path);
    first.setColorMatch(ColorMatch.manual);
    first.setTextColorHex('#BF5AF2');
    first.setHighlightColorHex('#30D158');
    first.setSecondaryColorHex('#0A84FF');
    first.setFrameRateLimit(FrameRateLimit.fps144);
    first.setResolution(RenderResolution.k4);
    first.setQuality(PlaybackQuality.batterySaver);
    first.dispose();

    final second = AppSettings(settingsPath: path);
    addTearDown(second.dispose);
    expect(second.colorMatch, ColorMatch.manual);
    expect(second.textColorHex, '#BF5AF2');
    expect(second.highlightColorHex, '#30D158');
    expect(second.secondaryColorHex, '#0A84FF');
    expect(second.frameRateLimit, FrameRateLimit.fps144);
    expect(second.resolution, RenderResolution.k4);
    expect(second.quality, PlaybackQuality.batterySaver);
    expect(second.usesManualColors, isTrue);
  });
}
