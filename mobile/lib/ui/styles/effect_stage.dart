import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../../core/settings.dart';

/// Shared inputs for the dedicated, high-fidelity mobile style renderers.
///
/// Each style renderer owns its painting and animation. It receives the full lyric
/// timeline so it can stage smooth hand-offs before and after [lineIndex].
class EffectStageArgs {
  const EffectStageArgs({
    required this.lyrics,
    required this.lineIndex,
    required this.time,
    required this.colors,
    required this.albumBackground,
    required this.canvas,
    required this.settings,
    required this.preview,
    this.fullScreen = false,
    this.duration,
    this.topInset = 0,
  });

  final Lyrics lyrics;
  final int lineIndex;
  final double time;
  final LyricColors colors;
  final AlbumBackground? albumBackground;
  final Size canvas;
  final AppSettings settings;
  /// Tiles: the lighter rendering paths.
  final bool preview;

  /// The Mac's full-screen surface (content scale capped); false is its preview surface (window
  /// stage and tiles).
  final bool fullScreen;

  /// The song's length (the demo loops at 32 s), when known.
  final double? duration;

  /// Full Screen: the safe area's top inset in canvas points (a notch or status bar), the Mac's
  /// `StyleEnvironment.topInset`. Zero elsewhere.
  final double topInset;

  LyricLine get line => lyrics.lines[lineIndex];

  /// The same stage at song time t (tests walk a song with it).
  EffectStageArgs atTime(double t) => EffectStageArgs(
        lyrics: lyrics,
        lineIndex: lineIndex,
        time: t,
        colors: colors,
        albumBackground: albumBackground,
        canvas: canvas,
        settings: settings,
        preview: preview,
        fullScreen: fullScreen,
        duration: duration,
        topInset: topInset,
      );
}
