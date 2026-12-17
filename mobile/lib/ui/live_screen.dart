import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../state/lyric_controller.dart';
import 'album_cover.dart';
import 'color_utils.dart';
import 'lyric_stage.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({
    super.key,
    required this.settings,
    required this.controller,
    this.onOpenStyles,
  });

  final AppSettings settings;
  final LyricController controller;
  final VoidCallback? onOpenStyles;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final interval = widget.settings.frameRateLimit.frameInterval;
    if (interval != null && _lastTick != null && elapsed - _lastTick! < interval) return;
    _lastTick = elapsed;
    widget.controller.tick();
  }

  String _matchChipKey(ColorMatch match) => switch (match) {
        ColorMatch.trueMatch => 'live-true-match',
        ColorMatch.vibrant => 'live-vibrant',
        ColorMatch.trueNeutrals => 'live-trueNeutrals',
        ColorMatch.manual => 'live-manual',
      };

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  String _fmt(double seconds) {
    final s = seconds.isFinite ? seconds.clamp(0, 359999).floor() : 0;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  String _timingLabel() {
    final c = widget.controller;
    final t = c.lyrics.timing;
    final source = c.lyrics.source.isEmpty ? 'Demo' : c.lyrics.source;
    if (c.lyrics.isInstrumental) return '$source · instrumental';
    if (c.lyrics.isUnsynced) return '$source · estimated timing';
    return '$source · ${t == LyricTiming.word ? 'word sync' : 'line sync'}${c.lyrics.lines.any((l) => l.timing == LineTiming.estimated || l.timing == LineTiming.refined) ? ' · estimated words' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: Listenable.merge([settings, controller]),
      builder: (context, _) {
        final track = controller.track;
        final duration = controller.duration <= 0 ? 1.0 : controller.duration;
        final style = settings.style;
        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                child: Row(
                  children: [
                    AlbumCover(fixture: controller.coverFixture, fallbackStyle: style, size: 48),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          Text('${track.artist} · ${track.album}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 12)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: settings.matchAlbum ? controller.colors.highlight.color.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: controller.colors.highlight.color.withValues(alpha: 0.45)),
                      ),
                      child: Text(settings.matchAlbum ? settings.colorMatch.shortTitle : 'Manual', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: controller.colors.text.color)),
                    ),
                    IconButton(
                      key: const Key('open-styles-button'),
                      tooltip: 'Styles',
                      onPressed: widget.onOpenStyles,
                      icon: const Icon(Icons.grid_view_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: KeyedSubtree(
                      key: const Key('live-stage'),
                      child: LyricStage(
                        style: style,
                        lyrics: controller.lyrics,
                        time: controller.time,
                        colors: controller.colors,
                        albumBackground: controller.albumBackground,
                        settings: settings,
                        duration: duration,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(_fmt(controller.time), style: const TextStyle(fontSize: 11, fontFeatures: [FontFeature.tabularFigures()])),
                        Expanded(
                          child: Slider(
                            key: const Key('live-seek-slider'),
                            value: controller.time.clamp(0.0, duration).toDouble(),
                            max: duration,
                            onChanged: controller.seek,
                          ),
                        ),
                        Text(_fmt(duration), style: const TextStyle(fontSize: 11, fontFeatures: [FontFeature.tabularFigures()])),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          key: const Key('prev-style-button'),
                          tooltip: 'Previous style',
                          onPressed: () => settings.stepStyle(-1),
                          icon: const Icon(Icons.chevron_left_rounded, size: 30),
                        ),
                        SizedBox(
                          width: 128,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilledButton(
                                key: const Key('play-button'),
                                onPressed: controller.togglePlay,
                                style: FilledButton.styleFrom(
                                  backgroundColor: controller.colors.text.color,
                                  foregroundColor: const Color(0xFF07090E),
                                  minimumSize: const Size(64, 42),
                                ),
                                child: Icon(controller.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 26),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('next-style-button'),
                          tooltip: 'Next style',
                          onPressed: () => settings.stepStyle(1),
                          icon: const Icon(Icons.chevron_right_rounded, size: 30),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 2,
                        children: [
                          for (final match in ColorMatch.values)
                            ChoiceChip(
                              key: Key(_matchChipKey(match)),
                              label: Text(match.shortTitle),
                              selected: settings.colorMatch == match,
                              onSelected: (_) => settings.setColorMatch(match),
                              visualDensity: VisualDensity.compact,
                            ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Album colors', style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.7))),
                              Switch(
                                key: const Key('live-album-switch'),
                                value: settings.matchAlbum,
                                onChanged: settings.setMatchAlbum,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        itemCount: controller.tracks.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, i) {
                          final demo = controller.tracks[i];
                          final selected = controller.track.id == demo.track.id;
                          return ChoiceChip(
                            key: Key('demo-track-${demo.track.id}'),
                            label: Text(demo.track.title, style: const TextStyle(fontSize: 11)),
                            selected: selected,
                            onSelected: (_) => controller.loadDemoTrack(demo),
                            visualDensity: VisualDensity.compact,
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${style.title} · ${_timingLabel()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.55)),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
