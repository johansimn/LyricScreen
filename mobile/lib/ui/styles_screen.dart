import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/demo_content.dart';
import '../core/settings.dart';
import '../core/style_catalog.dart';
import '../state/lyric_controller.dart';
import 'color_utils.dart';
import 'lyric_stage.dart';

class StylesScreen extends StatefulWidget {
  const StylesScreen({super.key, required this.settings, required this.controller});

  final AppSettings settings;
  final LyricController controller;

  @override
  State<StylesScreen> createState() => _StylesScreenState();
}

class _StylesScreenState extends State<StylesScreen> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  StyleFamily? _filter;
  double _previewTime = 4.95;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_syncTicker);
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant StylesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      oldWidget.settings.removeListener(_syncTicker);
      widget.settings.addListener(_syncTicker);
      _syncTicker();
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_syncTicker);
    _ticker.dispose();
    super.dispose();
  }

  void _syncTicker() {
    final animate = widget.settings.showPreviewAnimations && !widget.settings.reduceMotion;
    if (animate && !_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    } else if (!animate && _ticker.isActive) {
      _ticker.stop();
      _lastTick = null;
      if (_previewTime != 4.95) setState(() => _previewTime = 4.95);
    }
  }

  void _onTick(Duration elapsed) {
    final interval = widget.settings.frameRateLimit.frameInterval;
    if (interval != null && _lastTick != null && elapsed - _lastTick! < interval) return;
    _lastTick = elapsed;
    final t = (4.95 + elapsed.inMicroseconds / 1000000.0) % StyleSample.length;
    if (t != _previewTime) {
      setState(() => _previewTime = t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: Listenable.merge([settings, controller]),
      builder: (context, _) {
        final palette = controller.albumPalette;
        final colors = settings.colorsFor(palette);
        final album = settings.backdropFor(palette);
        final styles = _filter == null ? StyleID.values : StyleID.values.where((s) => s.family == _filter).toList();
        final width = MediaQuery.sizeOf(context).width;
        final columns = width >= 900 ? 3 : 2;
        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Styles', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
                          Text('All ${StyleID.values.length} styles · live preview uses the current album palette', style: const TextStyle(fontSize: 12, color: Colors.white60)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: colors.highlight.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colors.highlight.color.withValues(alpha: 0.4)),
                      ),
                      child: Text(settings.matchAlbum ? settings.colorMatch.shortTitle : 'Manual colors', style: TextStyle(fontSize: 11, color: colors.text.color, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  children: [
                    _filterChip(null, 'All (${StyleID.values.length})'),
                    for (final family in StyleFamily.values)
                      _filterChip(family, '${family.title} (${StyleID.values.where((s) => s.family == family).length})'),
                  ],
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.86,
                  ),
                  itemCount: styles.length,
                  itemBuilder: (context, index) {
                    final style = styles[index];
                    final selected = settings.style == style;
                    return _StyleCard(
                      key: Key('style-tile-${style.name}'),
                      style: style,
                      selected: selected,
                      pinned: settings.pinned.contains(style),
                      time: _previewTime,
                      colors: colors,
                      album: style.isMap ? null : album,
                      settings: settings,
                      onTap: () => settings.setStyle(style),
                      onPin: () => settings.togglePin(style),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _filterChip(StyleFamily? family, String label) {
    final selected = _filter == family;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: Key('family-filter-${family?.name ?? 'all'}'),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: selected,
        onSelected: (_) => setState(() => _filter = family),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({
    super.key,
    required this.style,
    required this.selected,
    required this.pinned,
    required this.time,
    required this.colors,
    required this.album,
    required this.settings,
    required this.onTap,
    required this.onPin,
  });

  final StyleID style;
  final bool selected;
  final bool pinned;
  final double time;
  final LyricColors colors;
  final AlbumBackground? album;
  final AppSettings settings;
  final VoidCallback onTap;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: selected ? Colors.white : Colors.white.withValues(alpha: 0.10),
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 14, offset: Offset(0, 6))],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LyricStage(
                      style: style,
                      lyrics: StyleSample.lyrics,
                      time: time,
                      colors: colors,
                      albumBackground: album,
                      settings: settings,
                      preview: true,
                    ),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: IconButton(
                        key: Key('pin-style-${style.name}'),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        onPressed: onPin,
                        icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined, color: pinned ? colors.highlight.color : Colors.white54),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    style.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w800 : FontWeight.w600),
                  ),
                ),
                if (selected)
                  Icon(Icons.check_circle, size: 15, color: colors.highlight.color),
              ],
            ),
            Text(style.family.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.white54)),
          ],
        ),
      ),
    );
  }
}
