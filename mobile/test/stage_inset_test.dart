import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/demo_content.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/core/style_catalog.dart';
import 'package:lyricscreen_mobile/ui/lyric_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/constellation_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:lyricscreen_mobile/ui/styles/mac_kit.dart';
import 'package:lyricscreen_mobile/ui/styles/origami_style.dart';
import 'package:material_ui/material_ui.dart';

/// The Mac's `StyleEnvironment.topInset`: Full Screen's safe-area top reaches the styles that
/// keep their content below it, and nothing else does.
void main() {
  const insetStyles = [StyleID.japanMap, StyleID.messages, StyleID.constellation, StyleID.notifications, StyleID.money, StyleID.web, StyleID.origami];

  EffectStageArgs argsOf(WidgetTester tester) {
    final mac = find.byWidgetPredicate((w) => w is MacStyleStage);
    if (mac.evaluate().isNotEmpty) return (tester.widget(mac.first) as MacStyleStage).args;
    return tester.widget<ConstellationStage>(find.byType(ConstellationStage)).args;
  }

  Future<void> pump(WidgetTester tester, StyleID style, {required bool fullScreen, double top = 44}) async {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(800, 600), padding: EdgeInsets.only(top: top)),
        child: SizedBox(
          width: 800,
          height: 600,
          child: LyricStage(
            style: style,
            lyrics: StyleSample.lyrics,
            time: 3,
            colors: AlbumColors.fallback().vibrant.lyrics,
            albumBackground: null,
            settings: settings,
            fullScreen: fullScreen,
          ),
        ),
      ),
    ));
  }

  for (final style in insetStyles) {
    testWidgets('${style.name} gets the safe-area top in Full Screen only', (tester) async {
      await pump(tester, style, fullScreen: true);
      expect(argsOf(tester).topInset, 44);
      expect(MacEnv.of(argsOf(tester)).topInset, 44);
      await pump(tester, style, fullScreen: false);
      expect(argsOf(tester).topInset, 0);
      expect(tester.takeException(), isNull);
    });
  }

  test('with Reduce Motion a style draws at its own rate, at most 60 fps, like the Mac', () {
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    MacEnv env(bool reduceMotion) => MacEnv(
          canvas: const Size(800, 600),
          font: settings.font,
          sizeScale: 1,
          colors: AlbumColors.fallback().vibrant.lyrics,
          album: null,
          fullScreen: true,
          reduceMotion: reduceMotion,
          lowPower: false,
          seed: 1,
        );
    const origami = OrigamiStyle();
    final p = origami.prepare(MacTimeline.of(StyleSample.lyrics, 32), env(true));
    final mid = (StyleSample.lyrics.lines.first.start + StyleSample.lyrics.lines.last.end) / 2;
    // Origami asks for 30 fps with Reduce Motion: a frame 1/60 s later waits, 1/30 s later draws.
    expect(macFrameDue(origami, p, env(true), mid, mid + 1 / 60), isFalse);
    expect(macFrameDue(origami, p, env(true), mid, mid + 1 / 30), isTrue);
    // Without Reduce Motion every display frame draws.
    expect(macFrameDue(origami, p, env(false), mid, mid + 1 / 120), isTrue);
    // Idle before the first figure: nothing moves until it is near.
    expect(macFrameDue(origami, p, env(false), -5, -4.9), isFalse);
    // A seek back always draws.
    expect(macFrameDue(origami, p, env(true), mid, mid - 1), isTrue);
  });
}
