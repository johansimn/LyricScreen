import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/flame_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('FlameStage paints ignited and reduce-motion frames without errors', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 420);

    for (final t in [4.2, 4.4, 4.95, 6.2, 9.0]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: FlameStage(
              args: EffectStageArgs(
                lyrics: StyleSample.lyrics,
                lineIndex: StyleSample.lyrics.lineIndexAt(t) ?? 0,
                time: t,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: canvas,
                settings: settings,
                preview: false,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $t');
    }

    settings.setReduceMotion(true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: flameStageAt(4.95, settings, palette, canvas),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

Widget flameStageAt(double t, AppSettings settings, AlbumPalette palette, Size canvas) {
  return FlameStage(
    args: EffectStageArgs(
      lyrics: StyleSample.lyrics,
      lineIndex: StyleSample.lyrics.lineIndexAt(t) ?? 0,
      time: t,
      colors: palette.lyrics,
      albumBackground: palette.background,
      canvas: canvas,
      settings: settings,
      preview: true,
    ),
  );
}
