import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/dj_booth_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('DJBoothStage paints club frames, handovers and reduce motion without errors', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    const canvas = Size(412, 620);

    for (final t in [4.2, 4.95, 6.2, 8.35, 15.6]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: DJBoothStage(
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

    // Preview tile frame.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 180,
            height: 225,
            child: DJBoothStage(
              args: EffectStageArgs(
                lyrics: StyleSample.lyrics,
                lineIndex: 1,
                time: 4.95,
                colors: palette.lyrics,
                albumBackground: palette.background,
                canvas: const Size(180, 225),
                settings: settings,
                preview: true,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'preview tile');

    settings.setReduceMotion(true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DJBoothStage(
          args: EffectStageArgs(
            lyrics: StyleSample.lyrics,
            lineIndex: 1,
            time: 4.95,
            colors: palette.lyrics,
            albumBackground: palette.background,
            canvas: canvas,
            settings: settings,
            preview: false,
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'reduce motion');
  });

  test('DJ Booth crowd follows the Mac: five rows of silhouettes, about a third with raised hands', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;
    EffectStageArgs args(bool preview) => EffectStageArgs(
          lyrics: StyleSample.lyrics,
          lineIndex: 0,
          time: 0,
          colors: palette.lyrics,
          albumBackground: palette.background,
          canvas: const Size(412, 860),
          settings: settings,
          preview: preview,
        );
    final full = debugDJCrowd(args(false));
    expect(full.rows, 5);
    expect(full.people, greaterThan(30));
    expect(full.raised, inInclusiveRange(0.15, 0.45));
    final preview = debugDJCrowd(args(true));
    expect(preview.people, lessThanOrEqualTo(80));
    expect(preview.people, lessThan(full.people));
  });
}
