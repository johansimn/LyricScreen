import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/settings.dart';
import '../core/style_catalog.dart';
import '../core/window_control.dart';
import '../state/lyric_controller.dart';
import 'lyric_stage.dart';
import 'styles/japan_map_style.dart';

/// Full Screen Lyrics, as on the Mac: the stage fills the display, the controls fade out (with
/// the pointer) after a moment of stillness, Esc leaves, ← → change the style and Space plays or
/// pauses. On desktops the window itself goes full screen; on phones the system bars hide.
class FullScreenStage extends StatefulWidget {
  const FullScreenStage({super.key, required this.settings, required this.controller, this.style});

  final AppSettings settings;
  final LyricController controller;

  /// The style to open with (the one being browsed); defaults to the selected style.
  final StyleID? style;

  /// Opens the full-screen stage over [context]'s navigator.
  static Future<void> open(BuildContext context, AppSettings settings, LyricController controller, {StyleID? style}) {
    return Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => FullScreenStage(settings: settings, controller: controller, style: style),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ));
  }

  @override
  State<FullScreenStage> createState() => _FullScreenStageState();
}

class _FullScreenStageState extends State<FullScreenStage> with SingleTickerProviderStateMixin {
  final FocusNode _focus = FocusNode(debugLabel: 'full-screen-stage');
  bool _chrome = true;
  Timer? _hide;
  late StyleID _style = widget.style ?? widget.settings.style;
  late final Ticker _ticker;
  Duration? _lastTick;

  /// The overview scene's clock: seconds since it started, restarting each time it comes back
  /// (the Mac's `overviewStart`).
  double _ambient = 0;
  double? _overviewStart;

  /// With no timed lyrics (waiting, looking, none, instrumental, plain), a style that draws
  /// without lyrics plays its overview, as the Mac's Full Screen does.
  bool get _overview {
    if (!_style.drawsWithoutLyrics) return false;
    final c = widget.controller;
    if (c.lyrics.isInstrumental || c.lyrics.lines.isEmpty) return true;
    return c.following && c.lyricsState != LyricsState.found;
  }

  @override
  void initState() {
    super.initState();
    unawaited(WindowControl.setFullScreen(true));
    _ticker = createTicker(_onTick)..start();
    _poke();
  }

  /// Drives the song clock at the display rate, or the frame-rate cap.
  void _onTick(Duration elapsed) {
    final interval = widget.settings.frameRateLimit.frameInterval;
    if (interval != null && _lastTick != null && elapsed - _lastTick! < interval) return;
    _lastTick = elapsed;
    widget.controller.tick();
    if (_overview) {
      final now = elapsed.inMicroseconds / 1e6;
      _overviewStart ??= now;
      // Reduce Motion holds the overview's first frame, as the Mac stops its display link.
      if (!widget.settings.reduceMotion) setState(() => _ambient = now - _overviewStart!);
    } else {
      _overviewStart = null;
      _ambient = 0;
    }
  }

  void _stepStyle(int d) {
    const all = StyleID.values;
    setState(() => _style = all[(all.indexOf(_style) + d + all.length) % all.length]);
    _poke();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _hide?.cancel();
    _focus.dispose();
    unawaited(WindowControl.setFullScreen(false));
    super.dispose();
  }

  /// Shows the controls, then fades them (and the pointer) out after 2.8 s of stillness.
  void _poke() {
    if (!_chrome) setState(() => _chrome = true);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _chrome = false);
    });
  }

  void _close() => Navigator.of(context).maybePop();

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.f11) {
      _close();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _stepStyle(-1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _stepStyle(1);
    } else if (key == LogicalKeyboardKey.space) {
      widget.controller.togglePlay();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final controller = widget.controller;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: _chrome ? SystemMouseCursors.basic : SystemMouseCursors.none,
        onHover: (_) => _poke(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _poke,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: AnimatedBuilder(
              animation: Listenable.merge([settings, controller]),
              builder: (context, _) {
                final style = _style;
                final status = _status(controller);
                final ink = style == StyleID.typeset ? const Color(0xFF1F1F1F) : Colors.white;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedSwitcher(
                      duration: settings.reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
                      child: KeyedSubtree(
                        key: ValueKey('${style.name}|${controller.track.id}'),
                        child: LyricStage(
                          style: style,
                          lyrics: _overview ? const Lyrics(lines: []) : controller.lyrics,
                          time: _overview ? (settings.reduceMotion ? 0 : _ambient % JapanMapStyle.ambientDuration) : controller.time,
                          colors: controller.colors,
                          albumBackground: controller.albumBackground,
                          settings: settings,
                          duration: controller.duration <= 0 ? 1 : controller.duration,
                          fullScreen: true,
                        ),
                      ),
                    ),
                    if (status != null) _statusView(controller, status, ink),
                    if (controller.lyricsState == LyricsState.plain && controller.following) _plainLyrics(controller, ink),
                    IgnorePointer(
                      ignoring: !_chrome,
                      child: AnimatedOpacity(
                        opacity: _chrome ? 1 : 0,
                        duration: settings.reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
                        child: _controls(context, controller),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The Mac's playback status lines (no song, no lyrics, lyrics unavailable).
  String? _status(LyricController c) {
    if (c.settings.followPlayers && c.canFollowPlayers && !c.following) return 'Play a song in your music player.';
    if (!c.following) return null;
    if (_style.drawsWithoutLyrics) {
      if (c.lyrics.isInstrumental) return 'Instrumental track';
      if (c.lyricsState == LyricsState.idle || c.lyricsState == LyricsState.loading) return 'Looking for lyrics…';
    }
    return switch (c.lyricsState) {
      LyricsState.notFound => 'No lyrics for this song.',
      LyricsState.unavailable => 'Lyrics are unavailable right now.',
      _ => null,
    };
  }

  Widget _statusView(LyricController c, String message, Color ink) => _style.drawsWithoutLyrics ? _statusChip(message, ink) : Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.track.title.isEmpty ? 'Full Screen Lyrics' : c.track.title,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: ink)),
            const SizedBox(height: 8),
            Text(message, style: TextStyle(fontSize: 14, color: ink.withValues(alpha: 0.72))),
          ],
        ),
      );

  /// Over an overview scene the status is a small capsule in the corner, leaving the map in view.
  Widget _statusChip(String message, Color ink) {
    final safe = MediaQuery.paddingOf(context);
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: EdgeInsets.only(left: safe.left + 24, top: safe.top + 22),
        child: DecoratedBox(
          decoration: const ShapeDecoration(color: Color.fromRGBO(0, 0, 0, 0.65), shape: StadiumBorder()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Text(message, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: ink)),
          ),
        ),
      ),
    );
  }

  Widget _plainLyrics(LyricController c, Color ink) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 105),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.track.title, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w600, color: ink)),
                const SizedBox(height: 6),
                Text('Lyrics without timing', style: TextStyle(fontSize: 13, color: ink.withValues(alpha: 0.72))),
                const SizedBox(height: 14),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      c.lyrics.lines.map((l) => l.displayText).join('\n'),
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, height: 1.5, color: ink),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _controls(BuildContext context, LyricController controller) {
    final style = _style;
    final settings = widget.settings;
    final selected = settings.style == style;
    final playing = controller.track.title.isNotEmpty && (controller.lyricsState == LyricsState.found || !controller.following);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 23),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (playing)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(controller.track.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 3),
                          Text(controller.track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.72))),
                        ],
                      ),
                    ),
                  ),
                const Spacer(),
                Tooltip(
                  message: 'Exit Full Screen (Esc)',
                  child: _Glass(
                    shape: const CircleBorder(),
                    child: InkWell(
                      key: const Key('exit-full-screen'),
                      customBorder: const CircleBorder(),
                      onTap: _close,
                      child: const SizedBox(width: 34, height: 34, child: Icon(Icons.close_fullscreen_rounded, size: 15)),
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            _Glass(
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _plainButton(Icons.chevron_left_rounded, 'Previous style (←)', () => _stepStyle(-1)),
                    const SizedBox(width: 9),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 110),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(style.family.title.toUpperCase(),
                              style: TextStyle(fontSize: 8, fontWeight: FontWeight.w600, letterSpacing: 1, color: Colors.white.withValues(alpha: 0.6))),
                          const SizedBox(height: 2),
                          Text(style.title, key: const Key('full-screen-style'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 9),
                    _plainButton(Icons.chevron_right_rounded, 'Next style (→)', () => _stepStyle(1)),
                    const SizedBox(width: 9),
                    Container(width: 1, height: 21, color: Colors.white.withValues(alpha: 0.2)),
                    const SizedBox(width: 9),
                    GestureDetector(
                      key: const Key('use-style'),
                      onTap: selected ? null : () => settings.setStyle(style),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: selected ? Colors.white.withValues(alpha: 0.12) : Colors.white,
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(selected ? 'Selected Style' : 'Use This Style',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: selected ? Colors.white.withValues(alpha: 0.6) : Colors.black)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _plainButton(IconData icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(width: 28, height: 30, child: Icon(icon, size: 20)),
        ),
      );
}

/// `.ultraThinMaterial` over the stage.
class _Glass extends StatelessWidget {
  const _Glass({required this.shape, required this.child});
  final ShapeBorder shape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Material(color: const Color(0x52303034), shape: shape, child: child),
      ),
    );
  }
}
