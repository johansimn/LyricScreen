import 'package:flutter_test/flutter_test.dart';
import 'package:lyricscreen_mobile/core/album_colors.dart';
import 'package:lyricscreen_mobile/core/models.dart';
import 'package:lyricscreen_mobile/core/settings.dart';
import 'package:lyricscreen_mobile/ui/styles/aurora_style.dart';
import 'package:lyricscreen_mobile/ui/styles/effect_stage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Aurora renders entry, sung, hand-off, reduced-motion and preview frames', (tester) async {
    const lyrics = Lyrics(lines: [
      LyricLine(
        start: 0,
        end: 4,
        text: 'Northern lights above',
        words: [
          LyricWord(text: 'Northern ', start: 0.2, end: 1.0),
          LyricWord(text: 'lights ', start: 1.1, end: 1.7),
          LyricWord(text: 'above', start: 1.8, end: 2.6),
        ],
        timing: LineTiming.source,
      ),
      LyricLine(
        start: 4,
        end: 8,
        text: 'Colours move with the sound',
        words: [
          LyricWord(text: 'Colours ', start: 4.2, end: 4.9),
          LyricWord(text: 'move ', start: 5.0, end: 5.5),
          LyricWord(text: 'with ', start: 5.6, end: 6.0),
          LyricWord(text: 'the ', start: 6.1, end: 6.4),
          LyricWord(text: 'sound', start: 6.5, end: 7.2),
        ],
        timing: LineTiming.source,
      ),
    ]);
    final settings = AppSettings.memory();
    addTearDown(settings.dispose);
    final palette = AlbumColors.fallback().vibrant;

    Future<void> frame(
      double time,
      int line, {
      Size size = const Size(412, 760),
      bool preview = false,
      bool reduceMotion = false,
      LyricColors? colors,
      AlbumBackground? background,
    }) async {
      settings.setReduceMotion(reduceMotion);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: AuroraStage(
                args: EffectStageArgs(
                  lyrics: lyrics,
                  lineIndex: line,
                  time: time,
                  colors: colors ?? palette.lyrics,
                  albumBackground: background ?? palette.background,
                  canvas: size,
                  settings: settings,
                  preview: preview,
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    await frame(-0.2, 0);
    await frame(0.35, 0);
    await frame(1.5, 0);
    await frame(3.9, 0);
    await frame(4.4, 1);
    await frame(6.8, 1);
    await frame(8.2, 1);
    await frame(2.0, 0, reduceMotion: true);
    await frame(2.0, 0, size: const Size(190, 260), preview: true);

    // Album-matched palettes: warm/cool cover, neutral artwork and a large canvas.
    const ember = LyricColors(
      text: RGBA(1, 1, 1),
      highlight: RGBA(0.96, 0.30, 0.18),
      secondary: RGBA(0.25, 0.60, 0.95, 0.7),
    );
    const emberBg = AlbumBackground(
      shadow: RGBA(0.06, 0.03, 0.03),
      surface: RGBA(0.32, 0.16, 0.12),
      light: RGBA(0.62, 0.28, 0.20),
    );
    const silver = LyricColors(
      text: RGBA(1, 1, 1),
      highlight: RGBA(0.55, 0.55, 0.55),
      secondary: RGBA(0.70, 0.70, 0.70, 0.5),
    );
    await frame(1.5, 0, colors: ember, background: emberBg);
    await frame(6.8, 1, colors: ember, background: emberBg);
    await frame(3.0, 0, size: const Size(1920, 1080), colors: ember, background: emberBg);
    await frame(2.0, 0, colors: silver, background: null);
  });
}
