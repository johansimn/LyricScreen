import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/demo_content.dart';
import '../core/lrclib.dart';
import '../core/now_playing.dart';
import '../core/settings.dart';
import '../core/spotify_source.dart';
import '../core/updater.dart';
import '../core/style_catalog.dart';
import '../core/window_control.dart';
import '../state/lyric_controller.dart';
import 'color_utils.dart';
import 'full_screen_stage.dart';
import 'lyric_backdrop.dart';
import 'lyric_stage.dart';
import 'update_sheet.dart';

/// The Mac's main window (`MainView`): a big stage playing the style you are browsing, the panel
/// bar over it, the style's name and actions, and every style below as a live tile. Live lyrics
/// play in Full Screen Lyrics, as on the Mac.
class MainWindow extends StatefulWidget {
  const MainWindow({super.key, required this.settings, required this.controller});

  final AppSettings settings;
  final LyricController controller;

  @override
  State<MainWindow> createState() => _MainWindowState();
}

enum TopPanel {
  size('Size'),
  font('Font'),
  screen('Screen'),
  colors('Colors'),
  lyrics('Live Lyrics'),
  performance('Performance');

  const TopPanel(this.title);
  final String title;
}

/// SwiftUI's macOS text styles, in points.
abstract final class MacText {
  static const caption = 10.0;
  static const callout = 12.0;
  static const body = 13.0;
  static const headline = 13.0;
  static const subheadline = 11.0;
  static const title2 = 17.0;
  static const title3 = 15.0;
}

const _motion = Duration(milliseconds: 240);
const _motionCurve = Cubic(0.25, 0.7, 0.25, 1);

class _MainWindowState extends State<MainWindow> with SingleTickerProviderStateMixin {
  late StyleID _browsing = widget.settings.style;
  TopPanel? _panel;
  bool _playerOpen = false;
  late final Ticker _ticker;
  final ValueNotifier<double> _stageTime = ValueNotifier(_sampleTime());
  final ValueNotifier<double> _tileTime = ValueNotifier(_sampleTime());
  Duration _lastStage = Duration.zero;
  Duration _lastTile = Duration.zero;

  static double _sampleTime() =>
      (DateTime.now().microsecondsSinceEpoch / 1e6) % StyleSample.length;

  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    // Look for a new GitHub release on launch and every few hours while the app runs.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate());
    _updateTimer = Timer.periodic(UpdateService.checkInterval, (_) => _checkForUpdate());
  }

  void _checkForUpdate() {
    if (!mounted) return;
    unawaited(UpdateService.instance.autoCheckIfDue(context));
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    _ticker.dispose();
    _stageTime.dispose();
    _tileTime.dispose();
    super.dispose();
  }

  /// One clock drives every preview: the stage at the display rate (or the frame-rate cap), the
  /// tiles at 30 fps at most, as on the Mac.
  void _tick(Duration elapsed) {
    final t = _sampleTime();
    final cap = widget.settings.frameRateLimit.frameInterval;
    if (cap == null || elapsed - _lastStage >= cap) {
      _lastStage = elapsed;
      _stageTime.value = t;
    }
    if (widget.settings.showPreviewAnimations && elapsed - _lastTile >= const Duration(microseconds: 33333)) {
      _lastTile = elapsed;
      _tileTime.value = t;
    }
  }

  void _step(int d) {
    const all = StyleID.values;
    setState(() => _browsing = all[(all.indexOf(_browsing) + d + all.length) % all.length]);
  }

  void _openFullScreen() => FullScreenStage.open(context, widget.settings, widget.controller, style: _browsing);

  /// The window shows the playing song's palette; with nothing playing, the manual colours.
  AlbumPalette? get _palette => widget.controller.following && widget.controller.track.title.isNotEmpty
      ? widget.controller.albumPalette
      : null;

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f11): _openFullScreen,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true, alt: true): _openFullScreen,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true, meta: true): _openFullScreen,
        const SingleActivator(LogicalKeyboardKey.escape): () => setState(() {
              _panel = null;
              _playerOpen = false;
            }),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: AnimatedBuilder(
            animation: Listenable.merge([settings, widget.controller]),
            builder: (context, _) => LayoutBuilder(builder: (context, box) {
              final compact = box.maxWidth < 760;
              final inset = MediaQuery.paddingOf(context);
              final stageHeight = compact
                  ? (box.maxHeight * 0.58).clamp(340.0, 640.0).roundToDouble()
                  : (box.maxHeight * 0.62).clamp(500.0, double.infinity).roundToDouble();
              final palette = _palette;
              final colors = settings.colorsFor(palette);
              final album = settings.backdropFor(palette);
              return Stack(
                children: [
                  CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: SizedBox(height: stageHeight, child: _stage(colors, album, compact)),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB((compact ? 16 : 28) + inset.left, 26,
                            (compact ? 16 : 28) + inset.right, 32 + inset.bottom),
                        sliver: _grid(colors, album, compact ? 2 : (box.maxWidth > 1700 ? 5 : 4)),
                      ),
                    ],
                  ),
                  if (!settings.onboarded)
                    Positioned.fill(child: _Onboarding(settings: settings, controller: widget.controller, time: _stageTime)),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }

  // MARK: Stage

  Widget _stage(LyricColors colors, AlbumBackground? album, bool compact) {
    final settings = widget.settings;
    final style = _browsing;
    // The iPhone's clock, Dynamic Island and home indicator: controls stay clear of them (taps
    // under the status bar never reach the app); the backdrop still runs edge to edge.
    final inset = MediaQuery.paddingOf(context);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: settings.reduceMotion ? Duration.zero : _motion,
            switchInCurve: _motionCurve,
            child: KeyedSubtree(
              key: ValueKey('backdrop-${style.name}'),
              child: LyricBackdrop(style: style, album: style.isMap ? null : album),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: 58 + inset.top, bottom: compact ? 150 : 104),
            child: AnimatedSwitcher(
              duration: settings.reduceMotion ? Duration.zero : _motion,
              switchInCurve: _motionCurve,
              child: KeyedSubtree(
                key: ValueKey('stage-${style.name}'),
                child: RepaintBoundary(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _stageTime,
                    builder: (context, t, _) => LyricStage(
                      key: const Key('window-stage'),
                      style: style,
                      lyrics: StyleSample.lyrics,
                      time: t,
                      colors: colors,
                      albumBackground: style.isMap ? null : album,
                      settings: settings,
                      duration: StyleSample.length,
                      backdrop: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_panel != null || _playerOpen)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() {
                  _panel = null;
                  _playerOpen = false;
                }),
              ),
            ),
          Align(
            alignment: Alignment.topCenter,
            child: Padding(padding: EdgeInsets.only(top: inset.top, left: inset.left, right: inset.right), child: _topBar(compact)),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(padding: EdgeInsets.only(left: 10 + inset.left), child: _Chevron(left: true, onTap: () => _step(-1))),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(padding: EdgeInsets.only(right: 10 + inset.right), child: _Chevron(left: false, onTap: () => _step(1))),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB((compact ? 20 : 32) + inset.left, 0, (compact ? 20 : 32) + inset.right, 24),
              child: compact
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [_header(compact), const SizedBox(height: 12), _dots()],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [Expanded(child: _header(compact)), const SizedBox(width: 24), _dots()],
                    ),
            ),
          ),
          AnimatedSwitcher(
            duration: settings.reduceMotion ? Duration.zero : _motion,
            switchInCurve: _motionCurve,
            transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
            child: _panel == null
                ? const SizedBox.shrink(key: ValueKey('no-panel'))
                : LayoutBuilder(
                    key: ValueKey(_panel),
                    builder: (context, box) => Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: 62 + inset.top, left: inset.left, right: inset.right),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: box.maxHeight - 74 - inset.top),
                          child: _panelView(_panel!),
                        ),
                      ),
                    ),
                  ),
          ),
          if (_playerOpen)
            Positioned(
              top: 56 + inset.top,
              right: 16 + inset.right,
              bottom: 12,
              child: Align(
                alignment: Alignment.topRight,
                child: _PlayerStatusCard(controller: widget.controller, settings: settings),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(bool compact) {
    final settings = widget.settings;
    final style = _browsing;
    final selected = settings.style == style;
    final pinned = settings.pinned.contains(style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(style.family.title.toUpperCase(),
            style: TextStyle(fontSize: MacText.caption, fontWeight: FontWeight.w600, letterSpacing: 1.2, color: Colors.white.withValues(alpha: 0.6))),
        const SizedBox(height: 6),
        Text(style.title,
            key: const Key('browsing-title'),
            style: TextStyle(fontFamily: serifFamily, fontSize: compact ? 30 : 40, fontWeight: FontWeight.w600, height: 1.1)),
        const SizedBox(height: 6),
        Text(style.blurb, style: TextStyle(fontSize: MacText.callout, color: Colors.white.withValues(alpha: 0.75))),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _WhiteCapsule(
              key: const Key('select-style'),
              label: selected ? 'Selected' : 'Select',
              enabled: !selected,
              onTap: () => settings.setStyle(style),
            ),
            const SizedBox(width: 10),
            _WhiteCircle(
              key: const Key('pin-style'),
              icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
              tooltip: pinned ? 'Unpin' : 'Pin',
              onTap: () => settings.togglePin(style),
            ),
            const SizedBox(width: 10),
            _WhiteCircle(
              key: const Key('open-full-screen-button'),
              icon: Icons.open_in_full_rounded,
              tooltip: 'Full Screen Lyrics (F11)',
              onTap: _openFullScreen,
            ),
          ],
        ),
      ],
    );
  }

  Widget _dots() => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final id in StyleID.values)
            GestureDetector(
              onTap: () => setState(() => _browsing = id),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: id == _browsing ? 1 : 0.3),
                ),
              ),
            ),
        ],
      );

  // MARK: Top bar

  Widget _topBar(bool compact) {
    final bar = _Frosted(
      radius: 100,
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final p in TopPanel.values)
            _PanelTab(
              key: Key('panel-${p.name}'),
              title: p.title,
              compact: compact,
              selected: _panel == p,
              onTap: () => setState(() {
                _playerOpen = false;
                _panel = _panel == p ? null : p;
              }),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.max,
        children: [
          if (!compact) const SizedBox(width: 80),
          Expanded(
            child: Center(
              heightFactor: 1,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: bar),
            ),
          ),
          const SizedBox(width: 8),
          _PlayerDots(
            controller: widget.controller,
            compact: compact,
            onTap: () => setState(() {
              _panel = null;
              _playerOpen = !_playerOpen;
            }),
          ),
        ],
      ),
    );
  }

  Widget _panelView(TopPanel p) {
    final s = widget.settings;
    return switch (p) {
      TopPanel.size => _SizePanel(settings: s),
      TopPanel.font => _FontPanel(settings: s),
      TopPanel.screen => _ScreenPanel(settings: s),
      TopPanel.colors => _ColorsPanel(settings: s),
      TopPanel.lyrics => _LiveLyricsPanel(
          settings: s,
          controller: widget.controller,
          onPlay: () {
            setState(() => _panel = null);
            _openFullScreen();
          },
        ),
      TopPanel.performance => _PerformancePanel(settings: s),
    };
  }

  // MARK: All styles

  Widget _grid(LyricColors colors, AlbumBackground? album, int columns) {
    final settings = widget.settings;
    return SliverMainAxisGroup(
      slivers: [
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Text('All styles', style: TextStyle(fontSize: MacText.title2, fontWeight: FontWeight.w600)),
          ),
        ),
        SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 16 / 12.4,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              final id = StyleID.values[i];
              return _Tile(
                key: Key('style-tile-${id.name}'),
                style: id,
                browsing: id == _browsing,
                selected: id == settings.style,
                pinned: settings.pinned.contains(id),
                colors: colors,
                album: id.isMap ? null : album,
                settings: settings,
                time: _tileTime,
                onTap: () => setState(() => _browsing = id),
              );
            },
            childCount: StyleID.values.length,
          ),
        ),
      ],
    );
  }
}

/// The platform's serif for titles (New York on Apple platforms).
String? get serifFamily => LyricFontChoice.newYork.family;

// MARK: - Pieces

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.style,
    required this.browsing,
    required this.selected,
    required this.pinned,
    required this.colors,
    required this.album,
    required this.settings,
    required this.time,
    required this.onTap,
  });

  final StyleID style;
  final bool browsing;
  final bool selected;
  final bool pinned;
  final LyricColors colors;
  final AlbumBackground? album;
  final AppSettings settings;
  final ValueListenable<double> time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: Container(
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: browsing || selected
                      ? Border.all(color: browsing ? Colors.white : Colors.white.withValues(alpha: 0.4), width: 2)
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: ValueListenableBuilder<double>(
                          valueListenable: time,
                          builder: (context, t, _) => LyricStage(
                            style: style,
                            lyrics: StyleSample.lyrics,
                            time: t,
                            colors: colors,
                            albumBackground: album,
                            settings: settings,
                            duration: StyleSample.length,
                            preview: true,
                          ),
                        ),
                      ),
                      if (pinned)
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                            child: const Icon(Icons.push_pin, size: 12, color: Colors.black),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Flexible(
                  child: Text(style.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: MacText.callout, fontWeight: FontWeight.w500)),
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Text('Selected', style: TextStyle(fontSize: MacText.caption, color: Colors.white.withValues(alpha: 0.55))),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// SwiftUI's `.ultraThinMaterial` on a dark window.
class _Frosted extends StatelessWidget {
  const _Frosted({required this.child, this.radius = 20, this.padding = EdgeInsets.zero, this.border = false});

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0x52303034),
            borderRadius: shape,
            border: border ? Border.all(color: Colors.white.withValues(alpha: 0.12)) : null,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _PanelTab extends StatelessWidget {
  const _PanelTab({super.key, required this.title, required this.selected, required this.onTap, this.compact = false});
  final String title;
  final bool compact; // a phone in portrait: all five tabs fit beside the player button
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? Colors.white.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(100),
          ),
          child: Text(title, style: const TextStyle(fontSize: MacText.callout + 1, fontWeight: FontWeight.w500)),
        ),
      ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.left, required this.onTap});
  final bool left;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 120,
          child: CustomPaint(painter: _ChevronPainter(left)),
        ),
      ),
    );
  }
}

/// SF Symbols' chevron at 26 pt, light weight.
class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.left);
  final bool left;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final dx = left ? 5.0 : -5.0;
    final path = Path()
      ..moveTo(c.dx + dx, c.dy - 11)
      ..lineTo(c.dx - dx, c.dy)
      ..lineTo(c.dx + dx, c.dy + 11);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.left != left;
}

class _WhiteCapsule extends StatelessWidget {
  const _WhiteCapsule({super.key, required this.label, required this.enabled, required this.onTap});
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(100)),
            child: Text(label, style: const TextStyle(fontSize: MacText.callout + 1, fontWeight: FontWeight.w600, color: Colors.black)),
          ),
        ),
      ),
    );
  }
}

class _WhiteCircle extends StatelessWidget {
  const _WhiteCircle({super.key, required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: Icon(icon, size: 16, color: Colors.black),
          ),
        ),
      ),
    );
  }
}

// MARK: - Panels

/// A frosted rounded card that floats over the stage (`PanelCard`).
class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.children, this.width = 320});
  final List<Widget> children;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 48, offset: Offset(0, 10))],
      ),
      child: _Frosted(
        radius: 20,
        border: true,
        padding: const EdgeInsets.all(18),
        child: SizedBox(
          width: width - 36,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _headline = TextStyle(fontSize: MacText.headline + 1, fontWeight: FontWeight.w700);
const _subheadline = TextStyle(fontSize: MacText.subheadline + 1, fontWeight: FontWeight.w600);
TextStyle get _caption => TextStyle(fontSize: MacText.caption + 1, color: Colors.white.withValues(alpha: 0.55), height: 1.3);
const _divider = Divider(height: 1, thickness: 1, color: Color(0x24FFFFFF));

class _MacToggle extends StatelessWidget {
  const _MacToggle({super.key, required this.title, this.detail, required this.value, required this.onChanged});
  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: MacText.body)),
              if (detail != null) ...[const SizedBox(height: 2), Text(detail!, style: _caption)],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Transform.scale(
          scale: 0.72,
          alignment: Alignment.topRight,
          child: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: const Color(0xFF0A84FF),
          ),
        ),
      ],
    );
  }
}

/// iOS: Spotify through its Web API. Connecting opens Spotify's own sign-in sheet once; the phone
/// keeps the sign-in in its Keychain.
class _SpotifyRow extends StatefulWidget {
  const _SpotifyRow({required this.source, required this.onChanged});
  final SpotifyPlayerSource source;
  final Future<void> Function() onChanged;

  @override
  State<_SpotifyRow> createState() => _SpotifyRowState();
}

class _SpotifyRowState extends State<_SpotifyRow> {
  bool _busy = false;
  String? _note;

  Future<void> _toggle() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    final s = widget.source;
    if (s.connected.value) {
      await s.disconnect();
    } else {
      final ok = await s.connect();
      if (ok == false && mounted) _note = "Spotify didn't connect. Try again.";
    }
    await widget.onChanged();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.source.connected,
      builder: (context, on, _) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Spotify', style: _headline),
                const SizedBox(height: 2),
                Text(
                  _note ?? (on ? 'Connected. LyricScreen follows Spotify on any device.' : 'Connect to follow Spotify here.'),
                  style: _caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _MacButton(on ? 'Disconnect' : 'Connect Spotify', onTap: _busy ? null : _toggle),
        ],
      ),
    );
  }
}

class _MacButton extends StatelessWidget {
  const _MacButton(this.label, {this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: enabled ? 0.16 : 0.06),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Text(label,
              style: TextStyle(fontSize: MacText.body, color: Colors.white.withValues(alpha: enabled ? 0.95 : 0.4))),
        ),
      ),
    );
  }
}

class _SizePanel extends StatelessWidget {
  const _SizePanel({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return _PanelCard(children: [
      const Text('Text Size', style: _headline),
      Row(
        children: [
          const Text('A', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: const Color(0xFF0A84FF),
                inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                thumbColor: Colors.white,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                key: const Key('text-size-slider'),
                value: s.textScale.clamp(0.5, 1.5),
                min: 0.5,
                max: 1.5,
                onChanged: s.setTextScale,
              ),
            ),
          ),
          const Text('A', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        ],
      ),
      Row(
        children: [
          Text('${(s.textScale * 100).round()}%',
              style: TextStyle(fontSize: MacText.body, color: Colors.white.withValues(alpha: 0.55), fontFeatures: const [FontFeature.tabularFigures()])),
          const Spacer(),
          _MacButton('Reset', onTap: (s.textScale - 1).abs() < 0.005 ? null : () => s.setTextScale(1)),
        ],
      ),
    ]);
  }
}

class _FontPanel extends StatelessWidget {
  const _FontPanel({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return _PanelCard(children: [
      const Text('Font', style: _headline),
      Column(
        children: [
          for (final f in LyricFontChoice.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => settings.setFont(f),
                  child: Container(
                    key: Key('font-${f.name}'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: settings.font == f ? Colors.white.withValues(alpha: 0.12) : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Text(f.title, style: TextStyle(fontFamily: f.family, fontSize: 15, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        if (settings.font == f) const Icon(Icons.check, size: 14),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      Text('Phone-screen styles always use the system font.', style: _caption),
    ]);
  }
}

class _ScreenPanel extends StatelessWidget {
  const _ScreenPanel({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return _PanelCard(children: [
      const Text('Screen', style: _headline),
      _MacToggle(
        key: const Key('settings-follow-players'),
        title: "Follow what's playing",
        detail: playerSourceNote(),
        value: s.followPlayers,
        onChanged: s.setFollowPlayers,
      ),
      _MacToggle(
        key: const Key('settings-keep-awake'),
        title: 'Keep the screen awake',
        detail: 'Only while music plays.',
        value: s.keepAwake,
        onChanged: s.setKeepAwake,
      ),
      if (WindowControl.isDesktop)
        _MacToggle(
          key: const Key('settings-always-on-top'),
          title: 'Keep the window on top',
          detail: 'Lyrics stay above other windows. Lock-screen lyrics are only possible on a Mac.',
          value: s.alwaysOnTop,
          onChanged: s.setAlwaysOnTop,
        ),
      _divider,
      const Material(type: MaterialType.transparency, child: UpdateSection()),
    ]);
  }
}

/// Where "Follow what's playing" reads from on this platform.
String playerSourceNote() {
  if (kIsWeb) return 'Not available in a browser.';
  if (Platform.isWindows) return 'Spotify, Apple Music, Media Player, browsers and any app in the Windows media controls.';
  if (Platform.isLinux) return 'Spotify, Rhythmbox, browsers and any MPRIS player.';
  if (Platform.isAndroid) return 'Spotify, YouTube Music and other players. Android asks you to allow notification access once.';
  if (Platform.isIOS && SpotifyPlayerSource.supported) {
    return 'The Music app (Apple Music), and Spotify once you connect it below. iOS asks for access to your media library once.';
  }
  if (Platform.isIOS) return 'The Music app (Apple Music). iOS asks for access to your media library once.';
  return 'Spotify and Apple Music.';
}

class _ColorsPanel extends StatelessWidget {
  const _ColorsPanel({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return _PanelCard(children: [
      const Text('Colors', style: _headline),
      _MacToggle(
        key: const Key('settings-match-album'),
        title: 'Match the album cover',
        detail:
            'Use cover colors for backgrounds and lyrics, in the window and live. Pick Manual to use your own colors in every style. Color match follows BeatBorder. Maps keep their navigation palette.',
        value: s.matchAlbum,
        onChanged: s.setMatchAlbum,
      ),
      if (s.matchAlbum) ...[
        _Segmented<ColorMatch>(
          values: ColorMatch.values,
          selected: s.colorMatch,
          label: (m) => m.shortTitle,
          onSelect: s.setColorMatch,
        ),
        Text(s.colorMatch.detail, style: _caption),
      ],
      _divider,
      Text(s.matchAlbum && s.colorMatch == ColorMatch.manual ? 'Manual colors (active)' : 'Manual colors', style: _subheadline),
      Text('Used when Color match is Manual or album matching is off.', style: _caption),
      _ColorRow(title: 'Lyric text', hex: s.textColorHex, onPick: s.setTextColorHex),
      _ColorRow(title: 'Highlight', hex: s.highlightColorHex, onPick: s.setHighlightColorHex),
      _ColorRow(title: 'Secondary text', hex: s.secondaryColorHex, onPick: s.setSecondaryColorHex),
      _MacButton('Reset Colors', onTap: s.resetColors),
    ]);
  }
}

class _Segmented<T> extends StatelessWidget {
  const _Segmented({required this.values, required this.selected, required this.label, required this.onSelect});
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(7)),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: GestureDetector(
                onTap: () => onSelect(v),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == selected ? Colors.white.withValues(alpha: 0.22) : Colors.transparent,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(label(v), maxLines: 1, style: const TextStyle(fontSize: MacText.subheadline, fontWeight: FontWeight.w500)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `ColorPicker` plus the Pure White / Pure Black presets.
class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.title, required this.hex, required this.onPick});
  final String title;
  final String hex;
  final ValueChanged<String> onPick;

  static const _swatches = [
    '#FFFFFF', '#000000', '#FFDB6B', '#FF9F0A', '#FF453A', '#FF375F', '#BF5AF2', '#5E5CE6',
    '#0A84FF', '#64D2FF', '#30D158', '#A2E86B', '#8E8E93', '#C7C7CC', '#F5E6C8', '#AC8E68',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(title, style: const TextStyle(fontSize: MacText.body)),
            const Spacer(),
            PopupMenuButton<String>(
              tooltip: title,
              color: const Color(0xFF2A2A2E),
              onSelected: onPick,
              itemBuilder: (context) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: SizedBox(
                    width: 176,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in _swatches)
                          GestureDetector(
                            onTap: () {
                              Navigator.of(context).pop();
                              onPick(c);
                            },
                            child: Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                color: colorOfHex(c),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
              child: Container(
                width: 38,
                height: 20,
                decoration: BoxDecoration(
                  color: colorOfHex(hex),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('Presets', style: _caption),
            const SizedBox(width: 7),
            _preset('#FFFFFF', Colors.white, Colors.black.withValues(alpha: 0.35)),
            const SizedBox(width: 7),
            _preset('#000000', Colors.black, Colors.white.withValues(alpha: 0.45)),
          ],
        ),
      ],
    );
  }

  Widget _preset(String value, Color fill, Color border) => Tooltip(
        message: value == '#FFFFFF' ? 'Pure White ($value)' : 'Pure Black ($value)',
        child: GestureDetector(
          onTap: () => onPick(value),
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: border)),
          ),
        ),
      );
}

class _PerformancePanel extends StatelessWidget {
  const _PerformancePanel({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return _PanelCard(children: [
      const Text('Performance', style: _headline),
      const Text('Frame rate', style: _subheadline),
      _presetGrid([
        for (final rate in FrameRateLimit.values) (rate.title, s.frameRateLimit == rate, () => s.setFrameRateLimit(rate)),
      ]),
      Text(s.frameRateLimit.detail, style: _caption),
      _divider,
      const Text('Resolution', style: _subheadline),
      _presetGrid([
        for (final res in RenderResolution.values) (res.title, s.resolution == res, () => s.setResolution(res)),
      ]),
      Text(s.resolution.detail, style: _caption),
      Text("Infinite uses your display's full refresh rate. Previews stay native.", style: _caption),
      _MacToggle(
        title: 'Animate style tiles',
        value: s.showPreviewAnimations,
        onChanged: s.setPreviewAnimations,
      ),
    ]);
  }

  Widget _presetGrid(List<(String, bool, VoidCallback)> items) {
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - 15) / 4;
      return Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          for (final (title, selected, run) in items)
            GestureDetector(
              onTap: run,
              child: Container(
                width: w,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: selected ? 0.14 : 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(title, style: const TextStyle(fontSize: MacText.caption + 1, fontWeight: FontWeight.w500)),
                      ),
                    ),
                    if (selected) const Icon(Icons.check, size: 10),
                  ],
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// The Mac's Live Lyrics panel writes lyrics on device; here it finds them: LRCLIB search and the
/// demo songs, played in Full Screen Lyrics.
class _LiveLyricsPanel extends StatefulWidget {
  const _LiveLyricsPanel({required this.settings, required this.controller, required this.onPlay});
  final AppSettings settings;
  final LyricController controller;
  final VoidCallback onPlay;

  @override
  State<_LiveLyricsPanel> createState() => _LiveLyricsPanelState();
}

class _LiveLyricsPanelState extends State<_LiveLyricsPanel> {
  final _query = TextEditingController();
  List<LrclibRecord> _results = const [];
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final records = await widget.controller.searchTracks(q);
      if (!mounted) return;
      setState(() {
        _results = records.take(8).toList();
        _searching = false;
        if (records.isEmpty) _error = 'No lyrics found for “$q”.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = e.toString().replaceFirst('LyricsApiException: ', '');
      });
    }
  }

  void _open(LrclibRecord record) {
    final lyrics = widget.controller.loadRecord(record);
    if (lyrics.isEmpty && !lyrics.isInstrumental) {
      setState(() => _error = 'This result has no usable words or timing.');
      return;
    }
    widget.settings.setFollowPlayers(false);
    widget.onPlay();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return _PanelCard(width: 340, children: [
      const Text('Live Lyrics', style: _headline),
      if (c.following && c.track.title.isNotEmpty)
        Text('Following ${c.playerApp ?? 'your player'}: “${c.track.title}”', style: const TextStyle(fontSize: MacText.callout + 1, fontWeight: FontWeight.w500))
      else
        Text('Play a song in your music player, or find lyrics to play here.', style: _caption),
      TextField(
        key: const Key('search-field'),
        controller: _query,
        onSubmitted: (_) => _search(),
        style: const TextStyle(fontSize: MacText.body),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Song or artist',
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.08),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
          suffixIcon: _searching
              ? const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6)))
              : IconButton(key: const Key('search-submit'), icon: const Icon(Icons.search, size: 16), onPressed: _search),
        ),
      ),
      if (_error != null) Text(_error!, style: _caption.copyWith(color: const Color(0xFFFF9F0A))),
      for (final r in _results)
        _ResultRow(
          title: r.trackName,
          detail: '${r.artistName}${r.syncedLyrics != null || r.lyricsfile != null ? '' : ' · text only'}',
          onTap: () => _open(r),
        ),
      _divider,
      const Text('Demo songs', style: _subheadline),
      for (final d in demoTracks)
        _ResultRow(
          key: Key('demo-track-${d.track.id}'),
          title: d.track.title,
          detail: d.track.artist,
          onTap: () {
            widget.settings.setFollowPlayers(false);
            c.loadDemoTrack(d);
            widget.onPlay();
          },
        ),
    ]);
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({super.key, required this.title, required this.detail, required this.onTap});
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(8)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: MacText.body, fontWeight: FontWeight.w500)),
              Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: _caption),
            ],
          ),
        ),
      ),
    );
  }
}

// MARK: - Player status

/// `PlayerDots`: the player LyricScreen follows, with a status dot; opens its checklist.
class _PlayerDots extends StatelessWidget {
  const _PlayerDots({required this.controller, required this.onTap, this.compact = false});
  final LyricController controller;
  final VoidCallback onTap;
  final bool compact; // a phone in portrait: the icon alone, so the five tabs fit

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const Key('player-dots'),
        onTap: onTap,
        child: _Frosted(
          radius: 100,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      // The Mac shows the player's own icon; iOS can't read other apps' icons,
                      // so the tile takes the player's colour.
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: controller.playerApp == 'Spotify'
                            ? const [Color(0xFF3BE477), Color(0xFF1DB954)]
                            : const [Color(0xFFFF5E7E), Color(0xFFFA2D48)],
                      ),
                    ),
                    child: const Icon(Icons.music_note_rounded, size: 15, color: Colors.white),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: playerDotColor(controller),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black.withValues(alpha: 0.6), width: 1.5),
                      ),
                    ),
                  ),
                ],
              ),
              if (controller.playerApp != null && !compact) ...[
                const SizedBox(width: 8),
                Text(controller.playerApp!, style: const TextStyle(fontSize: MacText.callout, fontWeight: FontWeight.w500)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Color playerDotColor(LyricController c) {
  if (!c.canFollowPlayers || !c.settings.followPlayers) return Colors.grey;
  if (c.playerAccess == PlayerAccess.needed) return const Color(0xFFFF9F0A);
  if (c.following && c.lyricsState == LyricsState.found) return const Color(0xFF30D158);
  if (c.following) return const Color(0xFFFFD60A);
  return Colors.grey;
}

/// `PlayerStatusView`: the checklist, the timing card and Look Again.
class _PlayerStatusCard extends StatelessWidget {
  const _PlayerStatusCard({required this.controller, required this.settings});
  final LyricController controller;
  final AppSettings settings;

  (String, Color) _status() {
    final c = controller;
    if (!c.canFollowPlayers) return ('Not available on this device', Colors.grey);
    if (!settings.followPlayers) return ("Following is off", Colors.grey);
    if (c.playerAccess == PlayerAccess.needed) return ('Needs permission', const Color(0xFFFF9F0A));
    if (!c.following) return ('Idle', const Color(0xFFFFD60A));
    return switch (c.lyricsState) {
      LyricsState.found => ('Synced', const Color(0xFF30D158)),
      LyricsState.loading => ('Looking for lyrics…', const Color(0xFFFFD60A)),
      LyricsState.plain => ('Lyrics available without timing', const Color(0xFFFFD60A)),
      LyricsState.unavailable => ('Lyrics service unavailable', const Color(0xFFFFD60A)),
      _ => ('No lyrics', const Color(0xFFFFD60A)),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final (headline, dot) = _status();
    final following = c.following && c.track.title.isNotEmpty;
    final state = c.lyricsState;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 10))],
        ),
        child: _Frosted(
          radius: 14,
          border: true,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: SizedBox(
            width: 304,
            // Scrolls when the preview is shorter than the card (a phone in landscape).
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (c.coverImage != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Image.memory(c.coverImage!, width: 34, height: 34, fit: BoxFit.cover, gaplessPlayback: true),
                      )
                    else
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(7)),
                        child: const Icon(Icons.music_note_rounded, size: 18),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.playerApp ?? 'Music player', style: _headline),
                          const SizedBox(height: 2),
                          Row(children: [
                            Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Flexible(child: Text(headline, style: _caption)),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _check(c.canFollowPlayers && settings.followPlayers, "Following what's playing", playerSourceNote()),
                _check(c.playerAccess != PlayerAccess.needed && c.canFollowPlayers, "LyricScreen can read what's playing",
                    c.playerAccess == PlayerAccess.needed ? 'Allow access below.' : null),
                _check(following, following ? '${c.playing ? 'Playing' : 'Paused'} “${c.track.title}”' : 'Nothing playing',
                    following ? c.track.artist : null),
                if (following)
                  switch (state) {
                    LyricsState.found => _check(true, 'Lyrics found',
                        c.lyrics.timing.name == 'word' ? 'Timed word by word' : 'Timed line by line (word timing estimated)'),
                    LyricsState.loading => _check(false, 'Looking for lyrics…', null),
                    LyricsState.plain => _check(true, 'Lyrics found', 'Read them in Full Screen Lyrics.'),
                    LyricsState.notFound => _check(false, 'Lyrics unavailable for this track', null),
                    LyricsState.unavailable => _check(false, 'Couldn’t reach the lyrics service', 'Use “Look Again” to retry.'),
                    _ => _check(false, 'Lyrics', 'Shown once this player is playing.'),
                  }
                else
                  _check(false, 'Lyrics', 'Shown once this player is playing.'),
                if (following) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('nudge-earlier'),
                          tooltip: 'Earlier',
                          onPressed: () => c.offset = c.offset - 0.05,
                          icon: const Icon(Icons.replay_rounded, size: 18),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text('${c.offset >= 0 ? '+' : ''}${c.offset.toStringAsFixed(2)} s',
                                  style: const TextStyle(fontSize: MacText.title3, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                              Text(c.offset == 0 ? 'lyrics on their own timing' : 'for this song only', style: _caption),
                              if (c.compensatedLatency > 0.03)
                                Text('Speaker delay ${(c.compensatedLatency * 1000).round()} ms compensated', style: _caption),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('nudge-later'),
                          tooltip: 'Later',
                          onPressed: () => c.offset = c.offset + 0.05,
                          icon: const Icon(Icons.forward_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _divider,
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (following && (state == LyricsState.plain || state == LyricsState.notFound || state == LyricsState.unavailable))
                      _MacButton('Look Again', onTap: c.retryLyrics),
                    const Spacer(),
                    _MacButton('Ask for Permission Again', onTap: c.canFollowPlayers ? c.requestPlayerAccess : null),
                  ],
                ),
                if (SpotifyPlayerSource.shared != null) ...[
                  const SizedBox(height: 12),
                  _SpotifyRow(source: SpotifyPlayerSource.shared!, onChanged: c.refreshAccess),
                ],
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _check(bool ok, String title, String? detail) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ok ? Icons.check_circle : Icons.circle_outlined,
                size: 16, color: ok ? const Color(0xFF30D158) : Colors.white.withValues(alpha: 0.45)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 2, style: const TextStyle(fontSize: MacText.callout + 1)),
                  if (detail != null) Text(detail, style: _caption),
                ],
              ),
            ),
          ],
        ),
      );
}

// MARK: - Onboarding

/// First launch: what LyricScreen does, connect a player, then pick a style in the window.
class _Onboarding extends StatefulWidget {
  const _Onboarding({required this.settings, required this.controller, required this.time});
  final AppSettings settings;
  final LyricController controller;
  final ValueListenable<double> time;

  @override
  State<_Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<_Onboarding> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.72),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        child: Container(
          width: 620,
          margin: const EdgeInsets.all(16),
          child: _Frosted(
            radius: 26,
            padding: const EdgeInsets.all(34),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: KeyedSubtree(key: ValueKey(_step), child: _page()),
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _step ? 18 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: i == _step ? 1 : 0.3),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String s) => Text(s,
      textAlign: TextAlign.center, style: TextStyle(fontFamily: serifFamily, fontSize: 28, fontWeight: FontWeight.w600));

  Widget _body(String s) =>
      Text(s, textAlign: TextAlign.center, style: TextStyle(fontSize: MacText.body + 1, color: Colors.white.withValues(alpha: 0.6), height: 1.35));

  Widget _button(String label, VoidCallback onTap, {Key? key}) => FilledButton(
        key: key,
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF0A84FF),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        child: Text(label, style: const TextStyle(fontSize: MacText.body + 1, fontWeight: FontWeight.w500)),
      );

  Widget _page() {
    final c = widget.controller;
    switch (_step) {
      case 0:
        final settings = widget.settings;
        return Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 220,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const LyricBackdrop(style: StyleID.visual, album: null),
                    ValueListenableBuilder<double>(
                      valueListenable: widget.time,
                      builder: (context, t, _) => LyricStage(
                        style: StyleID.visual,
                        lyrics: StyleSample.lyrics,
                        time: t,
                        colors: settings.manualColors,
                        albumBackground: null,
                        settings: settings,
                        duration: StyleSample.length,
                        backdrop: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _title('Lyrics across your screen'),
            const SizedBox(height: 16),
            _body("LyricScreen shows the words of whatever plays in your music player, full screen or in its window, lighting each word as it's sung."),
            const SizedBox(height: 16),
            _button('Continue', () => setState(() => _step = 1), key: const Key('onboarding-continue')),
          ],
        );
      case 1:
        final needs = c.canFollowPlayers && c.playerAccess == PlayerAccess.needed;
        return Column(
          children: [
            _title('Connect your player'),
            const SizedBox(height: 16),
            _body(c.canFollowPlayers
                ? 'LyricScreen reads the song and its playback position. ${playerSourceNote()} Nothing else is read.'
                : 'This device does not share what other apps play. Find lyrics in Live Lyrics instead.'),
            const SizedBox(height: 16),
            Container(
              width: 220,
              height: 130,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(16)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.queue_music_rounded, size: 40),
                  const SizedBox(height: 8),
                  Text(c.playerApp ?? 'Your music player', style: _headline),
                  const SizedBox(height: 4),
                  Text(
                    c.following ? 'Connected' : (needs ? 'Allow access' : 'Play a song'),
                    style: _caption.copyWith(color: c.following ? const Color(0xFF30D158) : null),
                  ),
                ],
              ),
            ),
            if (needs) ...[
              const SizedBox(height: 12),
              _MacButton('Allow Access', onTap: c.requestPlayerAccess),
            ],
            const SizedBox(height: 16),
            _button('Continue', () => setState(() => _step = 2), key: const Key('onboarding-continue')),
          ],
        );
      default:
        return Column(
          children: [
            const Icon(Icons.fullscreen_rounded, size: 44),
            const SizedBox(height: 16),
            _title('Press play, and enjoy the show'),
            const SizedBox(height: 16),
            _body('Pick a style below, start a song, and click Full Screen (or press F11). Esc leaves, ← → change the style.'),
            const SizedBox(height: 16),
            _button('Pick a Style', () => widget.settings.setOnboarded(true), key: const Key('onboarding-done')),
          ],
        );
    }
  }
}
