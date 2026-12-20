import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/fireworks_style.dart';
import 'package:lyricscreen_mobile/ui/styles/mac_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Fireworks' fades used pow(1 - x, …), and rounding could leave x a hair over 1: the alpha was NaN
/// and rounding it threw (the Mac app crashed on the same frame). Every frame of the demo song, at
/// the sizes the README is recorded at and a phone's, must paint.
void main() {
  for (final size in const [Size(1920, 1080), Size(390, 844)]) {
    test('Fireworks paints every 60 fps frame of the demo song at ${size.width.toInt()}x${size.height.toInt()}', () {
      const style = FireworksStyle();
      final env = MacEnv(
        canvas: size,
        font: AppSettings.memory().font,
        sizeScale: 1,
        colors: AlbumColors.fallback().vibrant.lyrics,
        album: null,
        fullScreen: true,
        reduceMotion: false,
        lowPower: false,
        seed: macStableHash('style-preview'),
      );
      final p = style.prepare(MacTimeline.of(StyleSample.lyrics, StyleSample.length), env);
      for (var f = 0; f < StyleSample.length * 60; f++) {
        final rec = ui.PictureRecorder();
        style.paint(Canvas(rec, Offset.zero & size), size, p, f / 60, env);
        rec.endRecording().dispose();
      }
    });
  }
}
