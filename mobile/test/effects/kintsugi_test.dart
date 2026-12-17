import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/kintsugi_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('KintsugiStage fractures, gilds and settles across the song', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 420);

    Future<void> frame(double t, {Size size = canvas, bool preview = false}) async {
      final line = StyleSample.lyrics.lineIndexAt(t) ?? 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: KintsugiStage(
              args: EffectStageArgs(
                lyrics: StyleSample.lyrics,
                lineIndex: line,
                time: t,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: size,
                settings: settings,
                preview: preview,
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'time $t preview $preview');
    }

    await frame(0.2); // before the first line
    await frame(0.85); // plate glow and first cracks
    await frame(4.45); // word pop during line one
    await frame(4.95); // active sung word
    await frame(6.2); // line hand-off
    await frame(11.8); // later line
    await frame(16.0, size: const Size(820, 440), preview: true);

    settings.setReduceMotion(true);
    await frame(4.95);
    await frame(16.0, size: const Size(820, 440), preview: true);
  });
}
