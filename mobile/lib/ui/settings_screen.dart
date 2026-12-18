import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/style_catalog.dart';
import '../core/window_control.dart';
import '../state/lyric_controller.dart';
import 'album_cover.dart';
import 'color_utils.dart';
import 'update_sheet.dart';

const _colorPresets = [
  '#FFFFFF',
  '#000000',
  '#F2F2F7',
  '#FFD60A',
  '#FF9F0A',
  '#FF453A',
  '#FF375F',
  '#BF5AF2',
  '#5E5CE6',
  '#0A84FF',
  '#64D2FF',
  '#30D158',
  '#8E8E93',
];

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.controller});

  final AppSettings settings;
  final LyricController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([settings, controller]),
      builder: (context, _) {
        final colors = controller.colors;
        return SafeArea(
          bottom: false,
          child: ListView(
            key: const Key('settings-scroll'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
            children: [
              const Text('Settings', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
              const SizedBox(height: 2),
              const Text('Colors, type, motion and the current album palette', style: TextStyle(fontSize: 12, color: Colors.white60)),
              const SizedBox(height: 14),
              _colorsCard(colors),
              _paletteCard(),
              _typographyCard(colors),
              _motionCard(),
              const UpdateSection(),
              _limitsCard(colors),
            ],
          ),
        );
      },
    );
  }

  Widget _card({required String title, String? subtitle, required Widget child, Color? accent}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xCC10151F),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: (accent ?? Colors.white).withValues(alpha: accent == null ? 0.08 : 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(subtitle, style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.55), height: 1.3)),
          ],
          const SizedBox(height: 10),
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
    );
  }

  Widget _colorsCard(LyricColors colors) {
    return _card(
      title: 'Colors',
      subtitle: 'Album colors or your own Manual palette. All modes use the same readability floor as the Mac app.',
      accent: colors.highlight.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('Match the album cover', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    SizedBox(height: 2),
                    Text('Use cover colors for backgrounds and lyrics in every mode.',
                        style: TextStyle(fontSize: 11, color: Colors.white54)),
                  ],
                ),
              ),
              Switch(
                key: const Key('settings-match-album'),
                value: settings.matchAlbum,
                onChanged: settings.setMatchAlbum,
              ),
            ],
          ),
          if (settings.matchAlbum) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ColorMatch>(
                key: const Key('settings-color-match'),
                showSelectedIcon: false,
                segments: [
                  for (final match in ColorMatch.values)
                    ButtonSegment<ColorMatch>(
                      value: match,
                      label: Text(match.shortTitle, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                    ),
                ],
                selected: {settings.colorMatch},
                onSelectionChanged: (selection) => settings.setColorMatch(selection.first),
              ),
            ),
            const SizedBox(height: 7),
            Text(settings.colorMatch.detail, style: TextStyle(fontSize: 11.5, color: Colors.white60, height: 1.35)),
          ],
          const SizedBox(height: 12),
          Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
          const SizedBox(height: 12),
          Text(
            settings.usesManualColors ? 'Manual colors (active)' : 'Manual colors',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          const Text(
            'Used when Color match is Manual or album matching is off.',
            style: TextStyle(fontSize: 11, color: Colors.white54),
          ),
          const SizedBox(height: 10),
          _swatchRow('settings-text', 'Lyric text', settings.textColorHex, settings.setTextColorHex),
          const SizedBox(height: 9),
          _swatchRow('settings-highlight', 'Highlight', settings.highlightColorHex, settings.setHighlightColorHex),
          const SizedBox(height: 9),
          _swatchRow('settings-secondary', 'Secondary text', settings.secondaryColorHex, settings.setSecondaryColorHex),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('settings-reset-colors'),
              onPressed: settings.resetColors,
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: const Text('Reset colors'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _swatchRow(String prefix, String label, String currentHex, ValueChanged<String> onPick) {
    final current = currentHex.toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
            const Spacer(),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: colorOfHex(current), shape: BoxShape.circle, border: Border.all(color: Colors.white38)),
            ),
            const SizedBox(width: 5),
            Text(current, style: const TextStyle(fontSize: 10.5, color: Colors.white54, fontFamily: 'monospace')),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hex in _colorPresets)
              Tooltip(
                message: hex,
                child: InkWell(
                  key: Key('$prefix-$hex'),
                  customBorder: const CircleBorder(),
                  onTap: () => onPick(hex),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colorOfHex(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: current == hex ? Colors.white : Colors.white.withValues(alpha: 0.18),
                        width: current == hex ? 2.5 : 1,
                      ),
                      boxShadow: current == hex
                          ? [BoxShadow(color: colorOfHex(hex).withValues(alpha: 0.5), blurRadius: 8, spreadRadius: 1)]
                          : null,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _paletteCard() {
    final fixture = controller.coverFixture;
    return _card(
      title: 'Current palette',
      subtitle: 'Tap a column to switch Color match. Manual uses your own colors on the live stage.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AlbumCover(fixture: fixture, fallbackStyle: settings.style, size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(controller.track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                    Text(controller.track.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white54)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              for (final match in ColorMatch.values) ...[
                if (match != ColorMatch.values.first) const SizedBox(width: 6),
                Expanded(child: _paletteTile(match)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _paletteTile(ColorMatch match) {
    final palette = match == ColorMatch.manual ? settings.manualPalette : controller.palettes[match];
    final selected = settings.matchAlbum && settings.colorMatch == match;
    final colors = palette.lyrics;
    final bg = palette.background;
    Widget dot(RGBA c) => Expanded(
          child: Container(
            height: 18,
            decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(5)),
          ),
        );
    return InkWell(
      key: Key('settings-palette-${match.name}'),
      borderRadius: BorderRadius.circular(13),
      onTap: () {
        settings.setColorMatch(match);
        if (!settings.matchAlbum) settings.setMatchAlbum(true);
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: bg.surface.color.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: selected ? Colors.white : Colors.white.withValues(alpha: 0.12), width: selected ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    match.shortTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                if (selected) const Icon(Icons.check_circle_rounded, size: 14),
              ],
            ),
            const SizedBox(height: 7),
            Row(children: [dot(colors.text), const SizedBox(width: 3), dot(colors.highlight), const SizedBox(width: 3), dot(colors.secondary.withAlpha(1))]),
            const SizedBox(height: 5),
            Row(children: [dot(bg.shadow), const SizedBox(width: 3), dot(bg.surface), const SizedBox(width: 3), dot(bg.light)]),
            const SizedBox(height: 6),
            Text(
              '${colors.highlight.hex} · ${colors.secondary.hex}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9, color: Colors.white54, fontFamily: 'monospace'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typographyCard(LyricColors colors) {
    return _card(
      title: 'Typography',
      subtitle: 'Text size and typeface apply to every lyric style on the live stage.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('Text size', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('${(settings.textScale * 100).round()}%', style: const TextStyle(fontSize: 12, color: Colors.white60, fontFamily: 'monospace')),
            ],
          ),
          Slider(
            key: const Key('settings-text-scale'),
            value: settings.textScale.clamp(0.6, 1.6).toDouble(),
            min: 0.6,
            max: 1.6,
            divisions: 20,
            onChanged: settings.setTextScale,
          ),
          const SizedBox(height: 4),
          const Text('Font', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 7),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final font in LyricFontChoice.values)
                ChoiceChip(
                  key: Key('settings-font-${font.name}'),
                  label: Text(font.title, style: const TextStyle(fontSize: 11)),
                  selected: settings.font == font,
                  onSelected: (_) => settings.setFont(font),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF090D14),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: colors.highlight.color.withValues(alpha: 0.26)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'See how the words look',
                  style: TextStyle(
                    fontFamily: settings.font.family,
                    fontWeight: FontWeight.w700,
                    fontSize: (17 * settings.textScale).clamp(12, 27).toDouble(),
                    color: colors.text.color,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Each word lights as it is sung',
                  style: TextStyle(
                    fontFamily: settings.font.family,
                    fontWeight: FontWeight.w600,
                    fontSize: (13 * settings.textScale).clamp(10, 22).toDouble(),
                    color: colors.highlight.color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _motionCard() {
    return _card(
      title: 'Motion & performance',
      subtitle: 'Quality sets effect detail. Frame rate caps delivery; Infinite follows the display refresh. Resolution sets the live stage target.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Playback quality', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<PlaybackQuality>(
              key: const Key('settings-quality'),
              showSelectedIcon: false,
              segments: [
                for (final quality in PlaybackQuality.values)
                  ButtonSegment<PlaybackQuality>(
                    value: quality,
                    label: Text(quality.title, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ),
              ],
              selected: {settings.quality},
              onSelectionChanged: (selection) => settings.setQuality(selection.first),
            ),
          ),
          const SizedBox(height: 4),
          Text(settings.quality.detail, style: const TextStyle(fontSize: 11, color: Colors.white54)),
          const SizedBox(height: 12),
          Text('Frame rate', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final rate in FrameRateLimit.values)
                ChoiceChip(
                  key: Key('settings-fps-${rate.storageKey}'),
                  label: Text(rate.title, style: const TextStyle(fontSize: 11)),
                  selected: settings.frameRateLimit == rate,
                  onSelected: (_) => settings.setFrameRateLimit(rate),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(settings.frameRateLimit.detail, style: const TextStyle(fontSize: 11, color: Colors.white54)),
          const SizedBox(height: 12),
          Text('Resolution', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final res in RenderResolution.values)
                ChoiceChip(
                  key: Key('settings-resolution-${res.name}'),
                  label: Text(res.title, style: const TextStyle(fontSize: 11)),
                  selected: settings.resolution == res,
                  onSelected: (_) => settings.setResolution(res),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(settings.resolution.detail, style: const TextStyle(fontSize: 11, color: Colors.white54)),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const Key('settings-reduce-motion'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: settings.reduceMotion,
            onChanged: settings.setReduceMotion,
            title: const Text('Reduce motion', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('Keep previews still and use gentle changes.', style: TextStyle(fontSize: 11, color: Colors.white54)),
          ),
          SwitchListTile.adaptive(
            key: const Key('settings-preview-animations'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: settings.showPreviewAnimations,
            onChanged: settings.setPreviewAnimations,
            title: const Text('Animate style previews', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('The Styles gallery plays the timed sample.', style: TextStyle(fontSize: 11, color: Colors.white54)),
          ),
          SwitchListTile.adaptive(
            key: const Key('settings-keep-awake'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: settings.keepAwake,
            onChanged: settings.setKeepAwake,
            title: const Text('Keep the screen awake', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('While music plays, the display stays on.', style: TextStyle(fontSize: 11, color: Colors.white54)),
          ),
          if (WindowControl.isDesktop)
            SwitchListTile.adaptive(
              key: const Key('settings-always-on-top'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: settings.alwaysOnTop,
              onChanged: settings.setAlwaysOnTop,
              title: const Text('Keep the window on top', style: TextStyle(fontSize: 13.5)),
              subtitle: const Text('Lyrics stay above other windows while you work.', style: TextStyle(fontSize: 11, color: Colors.white54)),
            ),
          SwitchListTile.adaptive(
            key: const Key('settings-haptics'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: settings.haptics,
            onChanged: settings.setHaptics,
            title: const Text('Haptics', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('Haptic feedback on supported phones.', style: TextStyle(fontSize: 11, color: Colors.white54)),
          ),
        ],
      ),
    );
  }

  Widget _limitsCard(LyricColors colors) {
    return _card(
      title: 'Music players',
      subtitle: 'LyricScreen follows the song your player reports, like the Mac app does with Spotify and Apple Music.',
      accent: colors.highlight.color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            key: const Key('settings-follow-players'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: settings.followPlayers,
            onChanged: settings.setFollowPlayers,
            title: const Text("Follow what's playing", style: TextStyle(fontSize: 13.5)),
            subtitle: Text(_playerSourceNote(), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ),
          const SizedBox(height: 6),
          const _NoteRow(icon: Icons.check_circle_outline_rounded, text: 'Also works on its own: built-in demo songs, a precise playback clock, all 40 lyric styles, LRCLIB search and timed lyrics, offline cache, album-color palettes and settings.'),
          const _NoteRow(icon: Icons.info_outline_rounded, text: 'Not possible outside the Mac: drawing lyrics on the lock screen, lining lyrics up by listening to the audio, and writing lyrics for songs LRCLIB does not have. iOS shares only the Music app’s player.'),
          const _NoteRow(icon: Icons.palette_outlined, text: 'Colors use the same OKLab True Match / Vibrant / True Whites & Blacks hues and 4.5:1 readability floor as LyricScreen on Mac, plus a remembered Manual palette.'),
        ],
      ),
    );
  }

  String _playerSourceNote() {
    if (kIsWeb) return 'Not available in a browser.';
    if (Platform.isWindows) return 'Spotify, Apple Music, Media Player, browsers and any app in the Windows media controls.';
    if (Platform.isLinux) return 'Spotify, Rhythmbox, browsers and any MPRIS player.';
    if (Platform.isAndroid) return 'Spotify, YouTube Music and other players. Android asks you to allow notification access once.';
    if (Platform.isIOS) return 'The Music app (Apple Music). iOS asks for access to your media library once.';
    return 'Spotify and Apple Music.';
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 16, color: Colors.white60),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 11.5, color: Colors.white70, height: 1.4))),
        ],
      ),
    );
  }
}
