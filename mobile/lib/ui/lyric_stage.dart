import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/style_catalog.dart';
import '../core/word_timing.dart';
import 'color_utils.dart';
import 'lyric_backdrop.dart';
import 'styles/aurora_style.dart';
import 'styles/cables_style.dart';
import 'styles/cereal_style.dart';
import 'styles/constellation_style.dart';
import 'styles/construction_style.dart';
import 'styles/slime_style.dart';
import 'styles/darts_style.dart';
import 'styles/dj_booth_style.dart';
import 'styles/effect_stage.dart';
import 'styles/mac_kit.dart';
import 'styles/branches_style.dart';
import 'styles/codestyle_style.dart';
import 'styles/fireworks_style.dart';
import 'styles/fisheye_style.dart';
import 'styles/fx_kit.dart';
import 'styles/neon_style.dart';
import 'styles/halo_style.dart';
import 'styles/liquid_glass_style.dart';
import 'styles/prism_style.dart';
import 'styles/rain_style.dart';
import 'styles/scope_style.dart';
import 'styles/spatial_style.dart';
import 'styles/vinyl_style.dart';
import 'styles/ship_style.dart';
import 'styles/typeset_style.dart';
import 'styles/visual_style.dart';
import 'styles/flame_style.dart';
import 'styles/hyperspace_style.dart';
import 'styles/japan_map_style.dart';
import 'styles/map_style.dart';
import 'styles/messages_style.dart';
import 'styles/money_style.dart';
import 'styles/notifications_style.dart';
import 'styles/ink_style.dart';
import 'styles/matrix_style.dart';
import 'styles/mosaic_style.dart';
import 'styles/stained_glass_style.dart';
import 'styles/orbit_style.dart';
import 'styles/origami_style.dart';
import 'styles/stardust_style.dart';
import 'styles/web_style.dart';

/// Renders one lyric style at [time] with album colours and a style-specific stage.
class LyricStage extends StatelessWidget {
  const LyricStage({
    super.key,
    required this.style,
    required this.lyrics,
    required this.time,
    required this.colors,
    required this.albumBackground,
    required this.settings,
    this.duration,
    this.preview = false,
    this.fullScreen = false,
    this.backdrop = true,
  });

  final StyleID style;
  final Lyrics lyrics;
  final double time;
  final LyricColors colors;
  final AlbumBackground? albumBackground;
  final AppSettings settings;
  final double? duration;
  final bool preview;

  /// Full Screen Lyrics (the Mac's fullScreen surface); otherwise the window/tile preview surface.
  final bool fullScreen;

  /// Draw the style backdrop behind the stage (the window draws one backdrop under everything).
  final bool backdrop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final outer = Size(constraints.maxWidth, constraints.maxHeight);
      final media = MediaQuery.of(context);
      final dpr = media.devicePixelRatio > 0 ? media.devicePixelRatio : 1.0;
      // Resolution presets scale the live stage's internal canvas so it lays out at the chosen
      // pixel target. Gallery previews stay at display resolution to keep the grid fast.
      final factor = preview || !outer.width.isFinite || !outer.height.isFinite || outer.isEmpty
          ? 1.0
          : settings.resolution.layoutFactor(width: outer.width, height: outer.height, devicePixelRatio: dpr);
      final canvas = factor == 1.0 ? outer : Size(outer.width * factor, outer.height * factor);
      // The Mac's topInset: Full Screen keeps lyrics clear of a notch or status bar.
      final topInset = fullScreen ? media.padding.top * factor : 0.0;
      final body = _buildBody(context, canvas, topInset);
      final Widget stage = backdrop
          ? LyricBackdrop(style: style, album: albumBackground, child: ClipRect(child: body))
          : ClipRect(child: body);
      if (factor == 1.0) return stage;
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: canvas.width,
            height: canvas.height,
            child: MediaQuery(
              data: media.copyWith(devicePixelRatio: dpr * factor),
              child: stage,
            ),
          ),
        ),
      );
    });
  }

  /// The Mac's Full Screen overview: with no lyrics to show, a style that draws without lyrics
  /// (Japan Map) plays its ambient scene, looping over [JapanMapStyle.ambientDuration].
  Widget? _overview(Size canvas, double topInset) {
    if (!fullScreen || !style.drawsWithoutLyrics || !(lyrics.isInstrumental || lyrics.lines.isEmpty)) return null;
    const none = Lyrics(lines: []);
    final scene = MacStyleStage<JapanMapPrepared>(
      style: const JapanMapStyle(),
      args: EffectStageArgs(
        lyrics: none,
        lineIndex: 0,
        time: time,
        colors: colors,
        albumBackground: albumBackground,
        canvas: canvas,
        settings: settings,
        preview: preview,
        fullScreen: true,
        duration: JapanMapStyle.ambientDuration,
        topInset: topInset,
      ),
    );
    if (!lyrics.isInstrumental) return scene;
    return Stack(fit: StackFit.expand, children: [scene, _MessageStage(text: 'Instrumental track', colors: colors, style: style)]);
  }

  Widget _buildBody(BuildContext context, Size canvas, double topInset) {
    final overview = _overview(canvas, topInset);
    if (overview != null) return overview;
    if (lyrics.isInstrumental) {
      return _MessageStage(text: 'Instrumental track', colors: colors, style: style);
    }
    final activeLyrics = lyrics.isUnsynced ? lyrics.estimatedForPlayback(songDuration: duration) : lyrics;
    if (activeLyrics.lines.isEmpty) {
      return _MessageStage(text: 'Play a song to see lyrics', colors: colors, style: style);
    }
    if (activeLyrics.isUnsynced && activeLyrics.lines.every((l) => l.words.isEmpty)) {
      return _UnsyncedStage(lyrics: activeLyrics, colors: colors, style: style);
    }
    final idx = activeLyrics.lineIndexAt(time) ?? 0;
    final line = activeLyrics.lines[idx];
    final lineIndex = idx;
    final typography = _Typography.forStage(style, settings, canvas, preview);
    final wordWidgets = <Widget>[];
    if (line.words.isEmpty) {
      wordWidgets.add(_plainLineText(line.displayText, typography, colors, active: false));
    } else {
      for (var i = 0; i < line.words.length; i++) {
        final w = line.words[i];
        final progress = w.progressAt(time);
        final active = time >= w.start && time < w.end;
        wordWidgets.add(_wordWidget(
          w,
          index: i,
          progress: progress,
          active: active,
          typography: typography,
          colors: colors,
          keyPrefix: preview ? 'preview-word-$i' : 'live-word-$lineIndex-$i',
        ));
      }
    }
    final effectArgs = EffectStageArgs(
      lyrics: activeLyrics,
      lineIndex: lineIndex,
      time: time,
      colors: colors,
      albumBackground: albumBackground,
      canvas: canvas,
      settings: settings,
      preview: preview,
      fullScreen: fullScreen,
      duration: duration,
      topInset: topInset,
    );
    final body = switch (style) {
      StyleID.ship => MacStyleStage<ShipPrepared>(style: const ShipStyle(), args: effectArgs),
      StyleID.fisheye => MacStyleStage<FisheyePrepared>(style: const FisheyeStyle(), args: effectArgs),
      StyleID.fisheyeVisual => MacStyleStage<FisheyePrepared>(style: const FisheyeStyle(showIcons: true), args: effectArgs),
      StyleID.visual => MacStyleStage<VisualPrepared>(style: const VisualStyle(), args: effectArgs),
      StyleID.codestyle => MacStyleStage<CodePrepared>(style: const CodestyleStyle(), args: effectArgs),
      StyleID.codestyleVisual => MacStyleStage<CodePrepared>(style: const CodestyleStyle(symbols: true), args: effectArgs),
      StyleID.typeset => MacStyleStage<TypesetPrepared>(style: const TypesetStyle(), args: effectArgs),
      StyleID.typesetInverted => MacStyleStage<TypesetPrepared>(style: const TypesetStyle(inverted: true), args: effectArgs),
      StyleID.branches => MacStyleStage<BranchesPrepared>(style: const BranchesStyle(), args: effectArgs),
      StyleID.web => MacStyleStage<WebPrepared>(style: const WebStyle(), args: effectArgs),
      StyleID.constellation => ConstellationStage(args: effectArgs),
      StyleID.messages => MacStyleStage<MessagesPrepared>(style: const MessagesStyle(), args: effectArgs),
      StyleID.notifications => MacStyleStage<NotificationsPrepared>(style: const NotificationsStyle(), args: effectArgs),
      StyleID.money => MacStyleStage<MoneyPrepared>(style: const MoneyStyle(), args: effectArgs),
      StyleID.map => MacStyleStage<MapPrepared>(style: const MapStyle(), args: effectArgs),
      StyleID.japanMap => MacStyleStage<JapanMapPrepared>(style: const JapanMapStyle(), args: effectArgs),
      StyleID.aurora => MacStyleStage<EffectLayout>(style: const AuroraStyle(), args: effectArgs),
      StyleID.ink => MacStyleStage<EffectLayout>(style: const InkStyle(), args: effectArgs),
      StyleID.neon => MacStyleStage<EffectLayout>(style: const NeonStyle(), args: effectArgs),
      StyleID.matrix => MatrixStage(args: effectArgs),
      StyleID.vinyl => MacStyleStage<EffectLayout>(style: const VinylStyle(), args: effectArgs),
      StyleID.stardust => MacStyleStage<EffectLayout>(style: const StardustStyle(), args: effectArgs),
      StyleID.prism => MacStyleStage<EffectLayout>(style: const PrismStyle(), args: effectArgs),
      StyleID.rain => MacStyleStage<EffectLayout>(style: const RainStyle(), args: effectArgs),
      StyleID.orbit => MacStyleStage<EffectLayout>(style: const OrbitStyle(), args: effectArgs),
      StyleID.scope => MacStyleStage<EffectLayout>(style: const ScopeStyle(), args: effectArgs),
      StyleID.liquidGlass => MacStyleStage<EffectLayout>(style: const LiquidGlassStyle(), args: effectArgs),
      StyleID.halo => MacStyleStage<EffectLayout>(style: const HaloStyle(), args: effectArgs),
      StyleID.spatial => MacStyleStage<EffectLayout>(style: const SpatialStyle(), args: effectArgs),
      StyleID.construction => ConstructionStage(args: effectArgs),
      StyleID.cables => CablesStage(args: effectArgs),
      StyleID.hyperspace => MacStyleStage<HyperspacePrepared>(style: const HyperspaceStyle(), args: effectArgs),
      StyleID.flame => MacStyleStage<FlamePrepared>(style: const FlameStyle(), args: effectArgs),
      StyleID.origami => MacStyleStage<OrigamiPrepared>(style: const OrigamiStyle(), args: effectArgs),
      StyleID.mosaic => MosaicStage(args: effectArgs),
      StyleID.djBooth => MacStyleStage<DJBoothPrepared>(style: const DJBoothStyle(), args: effectArgs),
      StyleID.darts => DartsStage(args: effectArgs),
      StyleID.slime => SlimeStage(args: effectArgs),
      StyleID.cereal => CerealStage(args: effectArgs),
      StyleID.stainedGlass => StainedGlassStage(args: effectArgs),
      StyleID.fireworks => MacStyleStage<FireworksPrepared>(style: const FireworksStyle(), args: effectArgs),
    };
    final fullBleed = switch (style) {
      StyleID.web || StyleID.constellation || StyleID.aurora || StyleID.ink ||
      StyleID.matrix || StyleID.stardust || StyleID.orbit ||
      StyleID.construction || StyleID.cables || StyleID.hyperspace ||
      StyleID.flame || StyleID.origami || StyleID.mosaic ||
      StyleID.djBooth || StyleID.darts || StyleID.slime || StyleID.cereal || StyleID.stainedGlass ||
      StyleID.fireworks => true,
      _ => false,
    };
    if (fullBleed || body is MacStyleStage) return body;
    return Padding(
      padding: EdgeInsets.all(preview ? 10 : 20),
      child: Center(child: body),
    );
  }

  Text _plainLineText(String text, _Typography typography, LyricColors colors, {bool active = true}) => Text(
        text,
        textAlign: TextAlign.center,
        style: typography.textStyle(
          color: style == StyleID.typeset || style == StyleID.typesetInverted
              ? _typesetInk(style, colors, albumBackground, typography)
              : (active ? colors.text.color : _unlitColor(colors)),
        ),
      );

  Color _unlitColor(LyricColors colors) => Color.lerp(colors.secondary.color, colors.text.color, 0.12)!;

  Widget _wordWidget(
    LyricWord word, {
    required int index,
    required double progress,
    required bool active,
    required _Typography typography,
    required LyricColors colors,
    String? keyPrefix,
  }) {
    final unlit = _unlitColor(colors);
    final lit = progress <= 0 ? unlit : Color.lerp(unlit, colors.text.color, progress)!;
    final shadow = progress > 0
        ? [
            Shadow(
              color: colors.highlight.color.withValues(alpha: 0.35 + 0.35 * progress),
              blurRadius: typography.size * 0.45,
            ),
          ]
        : null;
    return Text(
      word.display,
      key: keyPrefix == null ? null : ValueKey('$keyPrefix${active ? '-active' : ''}'),
      style: typography.textStyle(
        color: lit,
        shadows: shadow,
      ),
    );
  }

  // MARK: Kinetic Type

  // MARK: Motion Scenes

  Color _typesetInk(StyleID s, LyricColors colors, AlbumBackground? album, _Typography typography) {
    const dark = Color(0xFF0B0C0D);
    const light = Color(0xFFFBFAF8);
    final inverted = s == StyleID.typesetInverted;
    if (album == null) return inverted ? light : dark;
    if (inverted) return Color.lerp(light, album.light.color, 0.32)!;
    return Color.lerp(dark, album.surface.color, 0.71)!;
  }

  // MARK: Visualizers

  bool widgetKeyIsActive(Widget word) {
    final key = word.key;
    return key is ValueKey<String> && key.value.endsWith('-active');
  }

}

class _MessageStage extends StatelessWidget {
  const _MessageStage({required this.text, required this.colors, required this.style});
  final String text;
  final LyricColors colors;
  final StyleID style;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: colors.text.color, fontSize: 20, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _UnsyncedStage extends StatelessWidget {
  const _UnsyncedStage({required this.lyrics, required this.colors, required this.style});
  final Lyrics lyrics;
  final LyricColors colors;
  final StyleID style;

  @override
  Widget build(BuildContext context) {
    final dark = style != StyleID.typeset;
    final textColor = dark ? colors.text.color : const Color(0xFF1B1C20);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            for (final line in lyrics.lines) ...[
              Text(
                line.displayText,
                textAlign: TextAlign.center,
                style: TextStyle(color: textColor, fontSize: 17, fontWeight: FontWeight.w600, height: 1.3),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}


/// Typography resolved from style, font setting, canvas size and text-size slider.
class _Typography {
  const _Typography({required this.size, required this.family, required this.weight});
  final double size;
  final String? family;
  final FontWeight weight;

  factory _Typography.forStage(StyleID style, AppSettings settings, Size canvas, bool preview) {
    final base = preview ? math.min(canvas.width * 0.085, canvas.height * 0.19) : math.min(canvas.width * 0.072, canvas.height * 0.16);
    final scaled = (base * (preview ? 1.0 : settings.textScale)).clamp(11.0, 62.0).toDouble();
    final family = style == StyleID.codestyle || style == StyleID.codestyleVisual || style == StyleID.matrix || style == StyleID.scope
        ? 'monospace'
        : (style == StyleID.typeset || style == StyleID.typesetInverted ? 'serif' : settings.font.family);
    final weight = style == StyleID.typeset || style == StyleID.typesetInverted ? FontWeight.w600 : FontWeight.w700;
    return _Typography(size: scaled, family: family, weight: weight);
  }

  _Typography copyWith({double? size, String? family, FontWeight? weight}) =>
      _Typography(size: size ?? this.size, family: family ?? this.family, weight: weight ?? this.weight);

  TextStyle textStyle({required Color color, double? size, FontWeight? weight, List<Shadow>? shadows}) =>
      TextStyle(
        color: color,
        fontSize: size ?? this.size,
        fontFamily: family,
        fontWeight: weight ?? this.weight,
        height: 1.08,
        shadows: shadows,
      );
}
