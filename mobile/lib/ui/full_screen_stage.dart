import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../core/window_control.dart';
import '../state/lyric_controller.dart';
import 'lyric_stage.dart';

/// Full Screen Lyrics, as on the Mac: the stage fills the display, the controls fade out (with
/// the pointer) after a moment of stillness, Esc leaves, ← → change the style and Space plays or
/// pauses. On desktops the window itself goes full screen; on phones the system bars hide.
class FullScreenStage extends StatefulWidget {
  const FullScreenStage({super.key, required this.settings, required this.controller});

  final AppSettings settings;
  final LyricController controller;

  /// Opens the full-screen stage over [context]'s navigator.
  static Future<void> open(BuildContext context, AppSettings settings, LyricController controller) {
    return Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 240),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => FullScreenStage(settings: settings, controller: controller),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    ));
  }

  @override
  State<FullScreenStage> createState() => _FullScreenStageState();
}

class _FullScreenStageState extends State<FullScreenStage> {
  final FocusNode _focus = FocusNode(debugLabel: 'full-screen-stage');
  bool _chrome = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    unawaited(WindowControl.setFullScreen(true));
    _poke();
  }

  @override
  void dispose() {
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
      widget.settings.stepStyle(-1);
      _poke();
    } else if (key == LogicalKeyboardKey.arrowRight) {
      widget.settings.stepStyle(1);
      _poke();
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
          onDoubleTap: _close,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: AnimatedBuilder(
              animation: Listenable.merge([settings, controller]),
              builder: (context, _) {
                final style = settings.style;
                final status = _status(controller);
                final ink = style.name == 'typeset' ? const Color(0xFF1F1F1F) : Colors.white;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedSwitcher(
                      duration: settings.reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
                      child: KeyedSubtree(
                        key: ValueKey('${style.name}|${controller.track.id}'),
                        child: LyricStage(
                          style: style,
                          lyrics: controller.lyrics,
                          time: controller.time,
                          colors: controller.colors,
                          albumBackground: controller.albumBackground,
                          settings: settings,
                          duration: controller.duration <= 0 ? 1 : controller.duration,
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
    if (!c.following) return null;
    return switch (c.lyricsState) {
      LyricsState.notFound => 'No lyrics for this song.',
      LyricsState.unavailable => 'Lyrics are unavailable right now.',
      _ => null,
    };
  }

  Widget _statusView(LyricController c, String message, Color ink) => Center(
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
    final style = widget.settings.style;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 23),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (controller.track.title.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(10)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(controller.track.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        Text(
                          controller.playerApp == null ? controller.track.artist : '${controller.track.artist} · ${controller.playerApp}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.72)),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                Tooltip(
                  message: 'Exit Full Screen (Esc)',
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.16),
                    shape: const CircleBorder(),
                    child: InkWell(
                      key: const Key('exit-full-screen'),
                      customBorder: const CircleBorder(),
                      onTap: _close,
                      child: const SizedBox(width: 34, height: 34, child: Icon(Icons.close_fullscreen_rounded, size: 16)),
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(40),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous style (←)',
                    onPressed: () => widget.settings.stepStyle(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 110),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(style.family.title.toUpperCase(),
                            style: TextStyle(fontSize: 8, fontWeight: FontWeight.w600, letterSpacing: 1, color: Colors.white.withValues(alpha: 0.6))),
                        Text(style.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next style (→)',
                    onPressed: () => widget.settings.stepStyle(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                  if (controller.following) ...[
                    Container(width: 1, height: 21, color: Colors.white.withValues(alpha: 0.2), margin: const EdgeInsets.symmetric(horizontal: 6)),
                    IconButton(tooltip: 'Previous track', onPressed: controller.previousTrack, icon: const Icon(Icons.skip_previous_rounded)),
                    IconButton(
                      tooltip: controller.playing ? 'Pause (Space)' : 'Play (Space)',
                      onPressed: controller.togglePlay,
                      icon: Icon(controller.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    ),
                    IconButton(tooltip: 'Next track', onPressed: controller.nextTrack, icon: const Icon(Icons.skip_next_rounded)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
