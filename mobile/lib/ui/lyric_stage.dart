import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/lyric_context.dart';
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
import 'styles/ship_style.dart';
import 'styles/flame_style.dart';
import 'styles/hyperspace_style.dart';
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
      final body = _buildBody(context, canvas);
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

  Widget _buildBody(BuildContext context, Size canvas) {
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
    );
    final body = switch (style) {
      StyleID.ship => MacStyleStage<ShipPrepared>(style: const ShipStyle(), args: effectArgs),
      StyleID.fisheye || StyleID.fisheyeVisual => _kineticBody(
          wordWidgets: wordWidgets,
          line: line,
          lineIndex: lineIndex,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.visual => _visualBody(
          wordWidgets: wordWidgets,
          line: line,
          lineIndex: lineIndex,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.codestyle || StyleID.codestyleVisual => _codeBody(
          wordWidgets: wordWidgets,
          line: line,
          lineIndex: lineIndex,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.typeset || StyleID.typesetInverted => _typesetBody(
          line: line,
          colors: colors,
          album: albumBackground,
          canvas: canvas,
          typography: typography,
        ),
      StyleID.branches => _branchBody(
          wordWidgets: wordWidgets,
          line: line,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.web => WebStage(args: effectArgs),
      StyleID.constellation => ConstellationStage(args: effectArgs),
      StyleID.messages => _messagesBody(
          wordWidgets: wordWidgets,
          line: line,
          lineIndex: lineIndex,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.notifications => _notificationsBody(
          wordWidgets: wordWidgets,
          line: line,
          lineIndex: lineIndex,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.money => _moneyBody(
          wordWidgets: wordWidgets,
          line: line,
          lineIndex: lineIndex,
          typography: typography,
          colors: colors,
          canvas: canvas,
        ),
      StyleID.map || StyleID.japanMap => _mapBody(
          wordWidgets: wordWidgets,
          line: line,
          typography: typography,
          colors: colors,
          canvas: canvas,
          japan: style == StyleID.japanMap,
        ),
      StyleID.aurora => AuroraStage(args: effectArgs),
      StyleID.ink => InkStage(args: effectArgs),
      StyleID.neon => _neonBody(wordWidgets, typography, colors, canvas),
      StyleID.matrix => MatrixStage(args: effectArgs),
      StyleID.vinyl => _vinylBody(wordWidgets, typography, colors, canvas, time),
      StyleID.stardust => StardustStage(args: effectArgs),
      StyleID.prism => _paintedVisualizerBody(
          painter: _PrismPainter(colors: colors, t: time),
          wordWidgets: wordWidgets,
          typography: typography,
          colors: colors,
          glow: colors.highlight.color,
        ),
      StyleID.rain => _rainBody(wordWidgets, typography, colors, canvas, time),
      StyleID.orbit => OrbitStage(args: effectArgs),
      StyleID.scope => _scopeBody(wordWidgets, typography, colors, canvas, time),
      StyleID.liquidGlass => _liquidGlassBody(wordWidgets, typography, colors, canvas),
      StyleID.halo => _haloBody(wordWidgets, typography, colors, canvas),
      StyleID.spatial => _spatialBody(wordWidgets, typography, colors, canvas),
      StyleID.construction => ConstructionStage(args: effectArgs),
      StyleID.cables => CablesStage(args: effectArgs),
      StyleID.hyperspace => HyperspaceStage(args: effectArgs),
      StyleID.flame => FlameStage(args: effectArgs),
      StyleID.origami => OrigamiStage(args: effectArgs),
      StyleID.mosaic => MosaicStage(args: effectArgs),
      StyleID.djBooth => DJBoothStage(args: effectArgs),
      StyleID.darts => DartsStage(args: effectArgs),
      StyleID.slime => SlimeStage(args: effectArgs),
      StyleID.cereal => CerealStage(args: effectArgs),
      StyleID.stainedGlass => StainedGlassStage(args: effectArgs),
    };
    final fullBleed = switch (style) {
      StyleID.web || StyleID.constellation || StyleID.aurora || StyleID.ink ||
      StyleID.matrix || StyleID.stardust || StyleID.orbit ||
      StyleID.construction || StyleID.cables || StyleID.hyperspace ||
      StyleID.flame || StyleID.origami || StyleID.mosaic ||
      StyleID.djBooth || StyleID.darts || StyleID.slime || StyleID.cereal || StyleID.stainedGlass => true,
      _ => false,
    };
    if (fullBleed) return body;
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

  Widget _wordsWrap(List<Widget> words, {double spacing = 8, double runSpacing = 4, WrapAlignment wrapAlignment = WrapAlignment.center}) {
    return Wrap(
      spacing: spacing,
      runSpacing: runSpacing,
      alignment: wrapAlignment,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: words,
    );
  }

  // MARK: Kinetic Type

  Widget _visualBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required int lineIndex,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    final children = <Widget>[];
    for (var i = 0; i < wordWidgets.length; i++) {
      final rawWords = line.words;
      final active = i < rawWords.length && time >= rawWords[i].start && time < rawWords[i].end;
      final wordText = i < rawWords.length ? rawWords[i].display : '';
      final icon = _iconForWord(wordText);
      Widget chip = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: wordWidgets[i],
      );
      if (active) {
        chip = Container(
          decoration: BoxDecoration(
            color: colors.highlight.color.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.highlight.color.withValues(alpha: 0.6), width: 1.2),
            boxShadow: [
              BoxShadow(color: colors.highlight.color.withValues(alpha: 0.25), blurRadius: 22),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Transform.scale(scale: 1.1, child: chip),
        );
      }
      if (icon != null && i == _activeWordIndex(line)) {
        chip = Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: colors.highlight.color, size: typography.size * 0.85), const SizedBox(width: 4), chip]);
      }
      children.add(chip);
    }
    final width = math.min(canvas.width * 0.9, 780.0);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lineIndex > 0)
              Opacity(
                opacity: 0.38,
                child: Text(
                  '${lineIndex + 1}',
                  style: typography.textStyle(color: colors.highlight.color, size: typography.size * 0.32, weight: FontWeight.w500),
                ),
              ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: _wordsWrap(children, spacing: 4, runSpacing: 6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kineticBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required int lineIndex,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    final active = _activeWordIndex(line);
    if (style == StyleID.ship) {
      // Words land one by one on a wall that drifts in 3D.
      final width = math.min(canvas.width * 0.88, 760.0);
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateY(math.sin(time * 0.45) * 0.09),
        child: SizedBox(
          width: width,
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              for (var i = 0; i < wordWidgets.length; i++)
                Transform.translate(
                  offset: Offset(0, (1 - _wordProgress(line, i)) * 10),
                  child: Opacity(opacity: 0.35 + 0.65 * _wordProgress(line, i), child: wordWidgets[i]),
                ),
            ],
          ),
        ),
      );
    }
    // Fisheye: a three-word window around the sung word swells through a lens.
    final words = line.words;
    if (words.isEmpty) return _wordsWrap(wordWidgets);
    final focus = active < 0 ? 0 : active;
    final from = math.max(0, focus - 1);
    final to = math.min(words.length, focus + 2);
    final row = <Widget>[];
    for (var i = from; i < to; i++) {
      final dist = (i - focus).abs();
      final scale = dist == 0 ? 1.22 : (dist == 1 ? 0.96 : 0.8);
      row.add(Transform.scale(
        scale: scale,
        child: Opacity(opacity: dist == 0 ? 1 : 0.62, child: wordWidgets[i]),
      ));
    }
    final withIcons = style == StyleID.fisheyeVisual;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (withIcons && focus < words.length)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Icon(_iconForWord(words[focus].display) ?? Icons.center_focus_weak, color: colors.highlight.color, size: typography.size * 0.9),
            ),
          _wordsWrap(row, spacing: 10),
        ],
      ),
    );
  }

  IconData? _iconForWord(String word) {
    final w = word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    return switch (w) {
      'see' || 'look' || 'eyes' => Icons.visibility_outlined,
      'move' || 'run' || 'go' => Icons.directions_run,
      'font' => Icons.text_fields,
      'color' || 'highlight' => Icons.palette_outlined,
      'text' || 'words' => Icons.short_text,
      'size' || 'adjust' => Icons.format_size,
      'style' => Icons.auto_awesome,
      'screen' || 'preview' || 'phone' => Icons.smartphone,
      'live' => Icons.sensors,
      'play' || 'music' => Icons.play_circle_outline,
      'heart' || 'love' => Icons.favorite_outline,
      'star' || 'sky' => Icons.star_outline,
      _ => null,
    };
  }

  int _activeWordIndex(LyricLine line) {
    var active = -1;
    for (var i = 0; i < line.words.length; i++) {
      final w = line.words[i];
      if (time >= w.start) {
        active = i;
        if (time < w.end) break;
      }
    }
    return active;
  }

  double _wordProgress(LyricLine line, int i) {
    if (i >= line.words.length) return 0;
    return line.words[i].progressAt(time);
  }

  // MARK: Motion Scenes

  Widget _codeBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required int lineIndex,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    final cursorOn = ((time * 2.2).floor() % 2) == 0;
    final mono = typography.copyWith(family: 'monospace');
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
      width: math.min(canvas.width * 0.92, 760),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xE607090F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: colors.highlight.color, shape: BoxShape.circle)),
            const SizedBox(width: 7),
            Text('lyrics.${style == StyleID.codestyleVisual ? 'visual' : 'tsx'}', style: mono.textStyle(color: colors.secondary.color, size: typography.size * 0.36, weight: FontWeight.w500)),
            const Spacer(),
            Icon(Icons.code, color: colors.secondary.color, size: typography.size * 0.45),
          ]),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${lineIndex + 1}\n${lineIndex + 2}', style: mono.textStyle(color: colors.secondary.color, size: typography.size * 0.42, weight: FontWeight.w400).copyWith(height: 1.8)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('const lyric = "', style: mono.textStyle(color: colors.text.color.withValues(alpha: 0.55), size: typography.size * 0.46, weight: FontWeight.w400)),
                    Padding(
                      padding: const EdgeInsets.only(left: 14),
                      child: _wordsWrap(
                        [...wordWidgets, if (cursorOn) Text('▌', style: mono.textStyle(color: colors.highlight.color, size: typography.size * 0.7))],
                        wrapAlignment: WrapAlignment.start,
                        spacing: 4,
                      ),
                    ),
                    Text('";', style: mono.textStyle(color: colors.text.color.withValues(alpha: 0.55), size: typography.size * 0.46, weight: FontWeight.w400)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }

  Widget _typesetBody({
    required LyricLine line,
    required LyricColors colors,
    required AlbumBackground? album,
    required Size canvas,
    required _Typography typography,
  }) {
    final ink = _typesetInk(style, colors, album, typography);
    final words = line.words;
    final children = <Widget>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final reveal = ((time - w.start + 0.03) / 0.07).clamp(0.0, 1.0);
      if (reveal <= 0) continue;
      children.add(Transform.scale(
        scale: 0.78 + 0.22 * reveal,
        child: Opacity(
          opacity: reveal,
          child: Text(
            w.display,
            style: typography.copyWith(family: 'serif', size: typography.size * 1.08).textStyle(
                  color: ink,
                  weight: FontWeight.w500,
                ),
          ),
        ),
      ));
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(canvas.width * 0.78, 640)),
      child: _wordsWrap(children, spacing: 10, runSpacing: 4),
    );
  }

  Color _typesetInk(StyleID s, LyricColors colors, AlbumBackground? album, _Typography typography) {
    const dark = Color(0xFF0B0C0D);
    const light = Color(0xFFFBFAF8);
    final inverted = s == StyleID.typesetInverted;
    if (album == null) return inverted ? light : dark;
    if (inverted) return Color.lerp(light, album.light.color, 0.32)!;
    return Color.lerp(dark, album.surface.color, 0.71)!;
  }

  Widget _branchBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    final width = math.min(canvas.width * 0.88, 720.0);
    final height = math.max(160.0, math.min(canvas.height * 0.65, 360.0));
    final active = _activeWordIndex(line);
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: CustomPaint(painter: _BranchPainter(colors: colors, active: active, count: line.words.length, t: time))),
          Align(
            alignment: const Alignment(0, -0.15),
            child: _wordsWrap(
              [for (var i = 0; i < wordWidgets.length; i++) _nodeWord(wordWidgets[i], i == active, colors, typography)],
              spacing: 8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _nodeWord(Widget word, bool active, LyricColors colors, _Typography typography) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: active ? colors.highlight.color : colors.secondary.color.withValues(alpha: 0.45),
            shape: BoxShape.circle,
            boxShadow: active ? [BoxShadow(color: colors.highlight.color.withValues(alpha: 0.6), blurRadius: 10)] : null,
          ),
        ),
        const SizedBox(height: 4),
        word,
      ],
    );
  }

  // MARK: Phone Screens

  Widget _phoneFrame({required Widget child, required Size canvas, Color? borderColor}) {
    final width = math.min(canvas.width * 0.86, 380.0);
    return Container(
      width: width,
      constraints: BoxConstraints(maxHeight: math.max(140, canvas.height * 0.8)),
      decoration: BoxDecoration(
        color: const Color(0x66000000),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: borderColor ?? Colors.white.withValues(alpha: 0.16), width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 10))],
      ),
      clipBehavior: Clip.antiAlias,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(width: math.max(1, width - 4), child: child),
      ),
    );
  }

  Widget _messagesBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required int lineIndex,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    final prev = lineIndex > 0 ? lyrics.lines[lineIndex - 1].displayText : 'LyricScreen';
    return _phoneFrame(
      canvas: canvas,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.1)))),
            child: Row(children: [
              CircleAvatar(radius: 13, backgroundColor: colors.highlight.color.withValues(alpha: 0.4), child: Icon(Icons.music_note, size: 15, color: colors.text.color)),
              const SizedBox(width: 8),
              Expanded(child: Text('LyricScreen • now playing', overflow: TextOverflow.ellipsis, style: typography.textStyle(color: colors.text.color, size: 12, weight: FontWeight.w600))),
              Icon(Icons.chevron_right, color: colors.secondary.color, size: 18),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    constraints: const BoxConstraints(maxWidth: 270),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16).copyWith(bottomLeft: const Radius.circular(4))),
                    child: Text(prev, style: typography.textStyle(color: colors.secondary.color, size: typography.size * 0.48, weight: FontWeight.w500)),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    constraints: const BoxConstraints(maxWidth: 280),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [Color.lerp(colors.highlight.color, const Color(0xFF2563EB), 0.55)!, const Color(0xFF2563EB)]),
                      borderRadius: BorderRadius.circular(16).copyWith(bottomRight: const Radius.circular(4)),
                    ),
                    child: _wordsWrap(wordWidgets, spacing: 4, runSpacing: 2, wrapAlignment: WrapAlignment.end),
                  ),
                ),
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerLeft, child: SizedBox(width: 44, height: 20, child: Center(child: _TypingDots(time: time)))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _notificationsBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required int lineIndex,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    final cue = LyricContext.notificationCue(line.displayText, lineIndex);
    final prevLineText = lineIndex > 0 ? lyrics.lines[lineIndex - 1].displayText : 'Now Playing';
    final prevCue = lineIndex > 0 ? LyricContext.notificationCue(prevLineText, lineIndex - 1) : null;
    Widget card({required Widget content, required bool foreground, required Color accent}) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: (foreground ? const Color(0xFF1C1C24) : const Color(0xFF15151C)).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: foreground ? accent.withValues(alpha: 0.48) : Colors.white.withValues(alpha: 0.08)),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 18, offset: Offset(0, 6))],
          ),
          child: content,
        );
    final width = math.min(canvas.width * 0.92, 390.0);
    return SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.translate(
                offset: const Offset(0, 8),
                child: Transform.scale(
                  scale: 0.94,
                  child: Opacity(
                    opacity: 0.55,
                    child: card(
                      foreground: false,
                      accent: prevCue?.accentColor ?? colors.secondary.color,
                      content: Row(children: [
                        Icon(prevCue?.icon ?? Icons.music_note, color: prevCue?.accentColor ?? colors.secondary.color, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            prevLineText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: typography.textStyle(color: colors.secondary.color, size: typography.size * 0.52, weight: FontWeight.w500),
                          ),
                        ),
                        Text('1m', style: typography.textStyle(color: colors.secondary.color, size: 10, weight: FontWeight.w500)),
                      ]),
                    ),
                  ),
                ),
              ),
              card(
                foreground: true,
                accent: cue.accentColor,
                content: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [cue.accentColor, cue.accentColor.withValues(alpha: 0.65)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(cue.icon, color: Colors.white, size: 19),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                cue.app.toUpperCase(),
                                style: typography.textStyle(color: cue.accentColor, size: typography.size * 0.36, weight: FontWeight.w800).copyWith(letterSpacing: 0.6),
                              ),
                              if (cue.subtitle != null) ...[
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    '· ${cue.subtitle!}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: typography.textStyle(color: Colors.white.withValues(alpha: 0.65), size: typography.size * 0.36, weight: FontWeight.w600),
                                  ),
                                ),
                              ],
                              const Spacer(),
                              Text('now', style: typography.textStyle(color: colors.secondary.color, size: 10, weight: FontWeight.w500)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          _wordsWrap(wordWidgets, wrapAlignment: WrapAlignment.start, spacing: 4),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _moneyBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required int lineIndex,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
  }) {
    var runningBalance = 24800.0;
    final cue = LyricContext.moneyCue(line.displayText, lineIndex);
    for (var i = 0; i < lineIndex && i < lyrics.lines.length; i++) {
      runningBalance += LyricContext.moneyCue(lyrics.lines[i].displayText, i).amountValue;
    }
    final lineDur = math.max(0.45, line.end - line.start);
    final clearK = ((time - line.start) / (lineDur * 0.55)).clamp(0.0, 1.0);
    runningBalance += cue.amountValue * clearK;
    final isDebit = cue.isDebit;
    final roleCol = isDebit ? const Color(0xFFFF5E62) : const Color(0xFF45E38A);
    final sign = isDebit ? '-' : '+';
    final amountText = '$sign${LyricContext.formatMoney(cue.amountValue.abs())}';

    return _phoneFrame(
      canvas: canvas,
      child: Padding(
        padding: EdgeInsets.all(math.min(18.0, math.max(8.0, canvas.width * 0.045))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: roleCol.withValues(alpha: 0.22),
                child: Icon(isDebit ? Icons.north_east_rounded : Icons.south_west_rounded, color: roleCol, size: 17),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cue.counterparty,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.textStyle(color: colors.text.color, size: typography.size * 0.42, weight: FontWeight.w700),
                    ),
                    Text(
                      '${cue.statusNoun} · now',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.textStyle(color: roleCol, size: 11, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      amountText,
                      maxLines: 1,
                      style: typography.textStyle(color: roleCol, size: typography.size * 0.48, weight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Text('PAYMENT NOTE', maxLines: 1, overflow: TextOverflow.ellipsis, style: typography.textStyle(color: colors.secondary.color, size: 10, weight: FontWeight.w600).copyWith(letterSpacing: 1.4)),
            const SizedBox(height: 6),
            _wordsWrap(wordWidgets, wrapAlignment: WrapAlignment.start, spacing: 4),
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.account_balance_wallet_outlined, color: colors.secondary.color, size: 15),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Balance', maxLines: 1, overflow: TextOverflow.ellipsis, style: typography.textStyle(color: colors.secondary.color, size: 12, weight: FontWeight.w500)),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      LyricContext.formatMoney(runningBalance),
                      maxLines: 1,
                      style: typography.textStyle(color: Colors.white, size: 13, weight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _mapBody({
    required List<Widget> wordWidgets,
    required LyricLine line,
    required _Typography typography,
    required LyricColors colors,
    required Size canvas,
    required bool japan,
  }) {
    final accent = japan ? const Color(0xFF235071) : colors.highlight.color;
    return SizedBox(
      width: math.min(canvas.width * 0.92, 700),
      height: math.max(150, math.min(canvas.height * 0.7, 380)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _MapPainter(accent: accent, japan: japan, t: time)),
            if (japan)
              Center(
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateX(1.02)
                    ..rotateZ(-0.22),
                  child: SizedBox(
                    width: 210,
                    height: 210,
                    child: CustomPaint(painter: _CityGridPainter(color: accent)),
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xE60B0F16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.navigation, color: accent, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: _wordsWrap(wordWidgets, wrapAlignment: WrapAlignment.start, spacing: 4)),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: const Color(0xAA0B0F16), borderRadius: BorderRadius.circular(20)),
                child: Text(japan ? 'OSAKA · 3D' : 'NIGHT ROUTE', style: typography.textStyle(color: accent, size: 10, weight: FontWeight.w700).copyWith(letterSpacing: 1.2)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // MARK: Visualizers

  Widget _neonBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas) {
    final glow = colors.highlight.color;
    return SizedBox(
      width: math.min(canvas.width * 0.92, 760),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        decoration: BoxDecoration(
          color: const Color(0x550A0710),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: glow.withValues(alpha: 0.42), width: 1.4),
          boxShadow: [
            BoxShadow(color: glow.withValues(alpha: 0.35), blurRadius: 30, spreadRadius: 1),
            BoxShadow(color: colors.secondary.color.withValues(alpha: 0.22), blurRadius: 46, spreadRadius: 4),
          ],
        ),
        child: _wordsWrap(wordWidgets, spacing: 8),
      ),
    );
  }

  Widget _vinylBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas, double time) {
    return SizedBox(
      height: math.max(180, math.min(canvas.height * 0.8, 360)),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: time * 0.25,
            child: CustomPaint(
              size: const Size(240, 240),
              painter: _VinylPainter(accent: colors.highlight.color, colors: colors),
            ),
          ),
          Container(
            width: math.min(canvas.width * 0.74, 360),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xCC120E0C), borderRadius: BorderRadius.circular(14)),
            child: _wordsWrap(wordWidgets, spacing: 6),
          ),
        ],
      ),
    );
  }

  Widget _paintedVisualizerBody({
    required CustomPainter painter,
    required List<Widget> wordWidgets,
    required _Typography typography,
    required LyricColors colors,
    required Color glow,
  }) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(child: CustomPaint(painter: painter)),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0x33000000),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.24), blurRadius: 28)],
          ),
          child: _wordsWrap(wordWidgets, spacing: 9),
        ),
      ],
    );
  }

  Widget _rainBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas, double time) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        width: canvas.width,
        height: canvas.height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(child: CustomPaint(painter: _RainPainter(colors: colors, t: time))),
            Container(
              margin: const EdgeInsets.all(18),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0x44FFFFFF),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
              ),
              child: _wordsWrap(wordWidgets, spacing: 8),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scopeBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas, double time) {
    return SizedBox(
      width: math.min(canvas.width * 0.92, 760),
      height: math.max(160, math.min(canvas.height * 0.68, 330)),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: CustomPaint(painter: _ScopePainter(color: colors.highlight.color, t: time, active: colors.secondary.color))),
          _wordsWrap(wordWidgets, spacing: 8),
        ],
      ),
    );
  }

  Widget _liquidGlassBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas) {
    return SizedBox(
      width: math.min(canvas.width * 0.92, 720),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 8,
        children: [
          for (var i = 0; i < wordWidgets.length; i++)
            Builder(builder: (context) {
              final isActive = widgetKeyIsActive(wordWidgets[i]);
              if (!isActive) return Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6), child: wordWidgets[i]);
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(colors: [
                    Colors.white.withValues(alpha: 0.24),
                    colors.highlight.color.withValues(alpha: 0.22),
                  ]),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.2),
                  boxShadow: [
                    BoxShadow(color: colors.highlight.color.withValues(alpha: 0.35), blurRadius: 22),
                  ],
                ),
                child: Transform.scale(scale: 1.12, child: wordWidgets[i]),
              );
            }),
        ],
      ),
    );
  }

  bool widgetKeyIsActive(Widget word) {
    final key = word.key;
    return key is ValueKey<String> && key.value.endsWith('-active');
  }

  Widget _haloBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas) {
    return SizedBox(
      width: math.min(canvas.width * 0.92, 720),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 12,
        children: [
          for (var i = 0; i < wordWidgets.length; i++)
            Builder(builder: (context) {
              final active = widgetKeyIsActive(wordWidgets[i]);
              if (!active) return Padding(padding: const EdgeInsets.all(5), child: wordWidgets[i]);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: colors.highlight.color.withValues(alpha: 0.75), width: 1.6),
                  boxShadow: [
                    BoxShadow(color: colors.highlight.color.withValues(alpha: 0.55), blurRadius: 26, spreadRadius: 2),
                    BoxShadow(color: colors.secondary.color.withValues(alpha: 0.45), blurRadius: 38, spreadRadius: 6),
                  ],
                ),
                child: Transform.scale(scale: 1.1, child: wordWidgets[i]),
              );
            }),
        ],
      ),
    );
  }

  Widget _spatialBody(List<Widget> wordWidgets, _Typography typography, LyricColors colors, Size canvas) {
    return SizedBox(
      width: math.min(canvas.width * 0.94, 760),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 10,
        children: [
          for (var i = 0; i < wordWidgets.length; i++)
            Builder(builder: (context) {
              final active = widgetKeyIsActive(wordWidgets[i]);
              return AnimatedContainer(
                duration: Duration.zero,
                margin: EdgeInsets.symmetric(vertical: active ? 0 : 5),
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(
                  color: active ? Colors.white.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: active ? colors.highlight.color.withValues(alpha: 0.65) : Colors.white.withValues(alpha: 0.16),
                  ),
                  boxShadow: active
                      ? [
                          BoxShadow(color: colors.highlight.color.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8)),
                          const BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 8)),
                        ]
                      : null,
                ),
                child: Transform.scale(scale: active ? 1.08 : 0.96, child: wordWidgets[i]),
              );
            }),
        ],
      ),
    );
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

class _TypingDots extends StatelessWidget {
  const _TypingDots({required this.time});
  final double time;

  @override
  Widget build(BuildContext context) {
    final phase = ((time * 3).floor()) % 3;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        3,
        (i) => Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: i == phase ? 0.85 : 0.35),
            shape: BoxShape.circle,
          ),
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

// MARK: Painters

class _BranchPainter extends CustomPainter {
  _BranchPainter({required this.colors, required this.active, required this.count, required this.t});
  final LyricColors colors;
  final int active;
  final int count;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(12, size.height * 0.82);
    for (double x = 0; x <= size.width; x += 8) {
      final p = x / size.width;
      path.lineTo(x, size.height * (0.78 - 0.55 * math.pow(p, 0.72)));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.secondary.color.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    if (count > 0) {
      final progress = count == 0 ? 0.0 : ((active + 1) / count).clamp(0.0, 1.0);
      final metric = path.computeMetrics().first;
      final lit = metric.extractPath(0, metric.length * progress);
      canvas.drawPath(
        lit,
        Paint()
          ..color = colors.highlight.color.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 1.5),
      );
    }
  }

  @override
  bool shouldRepaint(_BranchPainter oldDelegate) => oldDelegate.active != active || oldDelegate.t != t || oldDelegate.count != count;
}

class _MapPainter extends CustomPainter {
  _MapPainter({required this.accent, required this.japan, required this.t});
  final Color accent;
  final bool japan;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = japan ? const Color(0xFF0B1119) : const Color(0xFF0B0C10));
    final grid = Paint()
      ..color = accent.withValues(alpha: 0.16)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 34) {
      canvas.drawLine(Offset(x, 0), Offset(x + 18, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 30) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y - 10), grid);
    }
    final route = Path()..moveTo(size.width * 0.14, size.height * 0.78);
    route.cubicTo(size.width * 0.36, size.height * 0.2, size.width * 0.58, size.height * 0.75, size.width * 0.86, size.height * 0.24);
    canvas.drawPath(
      route,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 1.2),
    );
    canvas.drawCircle(Offset(size.width * 0.86, size.height * 0.24), 5, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_MapPainter oldDelegate) => oldDelegate.t != t;
}

class _CityGridPainter extends CustomPainter {
  _CityGridPainter({required this.color});
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(Offset.zero & size, paint);
    for (var i = 1; i < 7; i++) {
      final d = size.width / 7 * i;
      canvas.drawLine(Offset(d, 0), Offset(d, size.height), paint..color = color.withValues(alpha: 0.28));
      canvas.drawLine(Offset(0, d), Offset(size.width, d), paint);
    }
  }

  @override
  bool shouldRepaint(_CityGridPainter oldDelegate) => oldDelegate.color != color;
}

class _VinylPainter extends CustomPainter {
  _VinylPainter({required this.accent, required this.colors});
  final Color accent;
  final LyricColors colors;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0B0A0A));
    final groove = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 1; i <= 10; i++) {
      canvas.drawCircle(c, r * (0.32 + i * 0.062), groove);
    }
    canvas.drawCircle(c, r * 0.30, Paint()..color = accent.withValues(alpha: 0.82));
    canvas.drawCircle(c, r * 0.045, Paint()..color = const Color(0xFF0B0A0A));
    final sheen = Paint()
      ..shader = SweepGradient(
        colors: [Colors.transparent, colors.secondary.color.withValues(alpha: 0.20), Colors.transparent, accent.withValues(alpha: 0.16), Colors.transparent],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r * 0.92, sheen);
    final arm = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(size.width * 0.82, size.height * 0.16), Offset(size.width * 0.68, size.height * 0.6), arm);
  }

  @override
  bool shouldRepaint(_VinylPainter oldDelegate) => false;
}

class _PrismPainter extends CustomPainter {
  _PrismPainter({required this.colors, required this.t});
  final LyricColors colors;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final spectrum = [
      colors.highlight.color,
      colors.secondary.color,
      colors.text.color,
      colors.highlight.color,
    ];
    final shader = LinearGradient(
      colors: spectrum.map((c) => c.withValues(alpha: 0.24)).toList(),
      begin: Alignment(-1 + math.sin(t * 0.4) * 0.12, -1),
      end: Alignment(1, 1),
    ).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = shader);
    for (var i = 0; i < 6; i++) {
      final x = size.width * (i + 0.5) / 6;
      final path = Path()..moveTo(x, 0)..lineTo(x + 16, size.height)..lineTo(x + 26, size.height)..lineTo(x + 10, 0)..close();
      canvas.drawPath(path, Paint()..color = spectrum[i % spectrum.length].withValues(alpha: 0.09));
    }
  }

  @override
  bool shouldRepaint(_PrismPainter oldDelegate) => oldDelegate.t != t;
}

class _RainPainter extends CustomPainter {
  _RainPainter({required this.colors, required this.t});
  final LyricColors colors;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xFF223646).withValues(alpha: 0.55), const Color(0xFF0B1218).withValues(alpha: 0.7)],
        ).createShader(rect),
    );
    final streak = Paint()
      ..color = const Color(0xFFC6E0F0).withValues(alpha: 0.18)
      ..strokeWidth = 1.2;
    for (var i = 0; i < 38; i++) {
      final x = (i * 37.0) % size.width;
      final speed = 90 + (i % 5) * 28.0;
      final y = (i * 53.0 + t * speed) % (size.height + 40) - 20;
      canvas.drawLine(Offset(x, y), Offset(x - 4, y + 18 + (i % 4) * 5), streak);
    }
    final mist = Paint()
      ..shader = RadialGradient(
        colors: [colors.lightAlpha, Colors.transparent],
      ).createShader(Rect.fromCircle(center: size.center(Offset.zero), radius: size.shortestSide * 0.62));
    canvas.drawRect(rect, mist);
  }

  @override
  bool shouldRepaint(_RainPainter oldDelegate) => oldDelegate.t != t;
}

extension on LyricColors {
  Color get lightAlpha => text.color.withValues(alpha: 0.10);
}

class _ScopePainter extends CustomPainter {
  _ScopePainter({required this.color, required this.active, required this.t});
  final Color color;
  final Color active;
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = color.withValues(alpha: 0.10)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += size.height / 6) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (double x = 0; x < size.width; x += size.width / 8) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    final wave = Path();
    final mid = size.height / 2;
    for (double x = 0; x <= size.width; x += 4) {
      final p = x / size.width * math.pi * 2;
      final y = mid +
          math.sin(p * 5 + t * 2.3) * size.height * 0.16 +
          math.sin(p * 13 - t * 3.1) * size.height * 0.05;
      if (x == 0) {
        wave.moveTo(x, y);
      } else {
        wave.lineTo(x, y);
      }
    }
    canvas.drawPath(
      wave,
      Paint()
        ..color = color.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 0.8),
    );
    final beamX = ((t * 0.35) % 1.0) * size.width;
    canvas.drawLine(Offset(beamX, 0), Offset(beamX, size.height), Paint()..color = active.withValues(alpha: 0.28)..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_ScopePainter oldDelegate) => oldDelegate.t != t;
}
