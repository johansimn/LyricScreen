import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'album_colors.dart';
import 'models.dart';
import 'style_catalog.dart';

RGBA rgbaFromHex(String hex, {double alpha = 1}) {
  final s = hex.replaceFirst('#', '');
  if (s.length != 6) return const RGBA(1, 1, 1, 1);
  final v = int.tryParse(s, radix: 16);
  if (v == null) return const RGBA(1, 1, 1, 1);
  return RGBA(((v >> 16) & 0xFF) / 255, ((v >> 8) & 0xFF) / 255, (v & 0xFF) / 255, alpha);
}

String hexFromRgba(RGBA c) => c.hex;

/// Playback and effect detail target, matching BeatBorder's three quality tiers.
enum PlaybackQuality {
  batterySaver('Battery Saver', '30 fps target, lighter effects', 30),
  balanced('Balanced', '60 fps target across all styles', 60),
  maximum('Maximum', 'Up to 120 fps when the display allows', 120);

  const PlaybackQuality(this.title, this.detail, this.fps);
  final String title;
  final String detail;
  final int fps;

  static PlaybackQuality fromName(String? name) =>
      PlaybackQuality.values.firstWhere((q) => q.name == name, orElse: () => PlaybackQuality.balanced);
}

/// User settings, matching the macOS defaults and persisted as JSON.
class AppSettings extends ChangeNotifier {
  AppSettings({String? settingsPath, bool load = true}) : _path = settingsPath {
    if (load) _load();
  }

  /// Test-friendly in-memory settings: never reads or writes the disk.
  AppSettings.memory() : _path = null;

  final String? _path;

  bool enabled = true;
  StyleID style = StyleID.visual;
  List<StyleID> pinned = [StyleID.visual, StyleID.messages];
  double textScale = 1.0;
  LyricFontChoice font = LyricFontChoice.sfPro;
  bool matchAlbum = true;
  ColorMatch colorMatch = ColorMatch.vibrant;
  bool reduceMotion = false;
  bool haptics = true;
  bool showPreviewAnimations = true;
  PlaybackQuality quality = PlaybackQuality.balanced;
  String textColorHex = '#FFFFFF';
  String highlightColorHex = '#FFD60A';
  String secondaryColorHex = '#8E8E93';

  RGBA get manualText => rgbaFromHex(textColorHex);
  RGBA get manualHighlight => rgbaFromHex(highlightColorHex);
  RGBA get manualSecondary => rgbaFromHex(secondaryColorHex);

  LyricColors get manualColors =>
      LyricColors(text: manualText, highlight: manualHighlight, secondary: manualSecondary);

  /// Lyrics colours for the window and live stage: album palette when match is on, else manual.
  LyricColors colorsFor(AlbumPalette? palette) =>
      matchAlbum && palette != null ? palette.lyrics : manualColors;

  /// Album backdrop when matching, null when manual colors should use the style backdrop.
  AlbumBackground? backdropFor(AlbumPalette? palette) =>
      matchAlbum && palette != null ? palette.background : null;

  void setStyle(StyleID value) {
    if (style == value) return;
    style = value;
    _changed();
  }

  void stepStyle(int delta) {
    final values = StyleID.values;
    final i = values.indexOf(style);
    style = values[(i + delta + values.length) % values.length];
    _changed();
  }

  void setColorMatch(ColorMatch value) {
    if (colorMatch == value) return;
    colorMatch = value;
    _changed();
  }

  void setMatchAlbum(bool value) {
    if (matchAlbum == value) return;
    matchAlbum = value;
    _changed();
  }

  void setTextScale(double value) {
    final v = value.clamp(0.6, 1.6);
    if (textScale == v) return;
    textScale = v;
    _changed();
  }

  void setFont(LyricFontChoice value) {
    if (font == value) return;
    font = value;
    _changed();
  }

  void setReduceMotion(bool value) {
    if (reduceMotion == value) return;
    reduceMotion = value;
    _changed();
  }

  void setHaptics(bool value) {
    if (haptics == value) return;
    haptics = value;
    _changed();
  }

  void setPreviewAnimations(bool value) {
    if (showPreviewAnimations == value) return;
    showPreviewAnimations = value;
    _changed();
  }

  void setQuality(PlaybackQuality value) {
    if (quality == value) return;
    quality = value;
    _changed();
  }

  void setTextColorHex(String hex) {
    textColorHex = hex;
    _changed();
  }

  void setHighlightColorHex(String hex) {
    highlightColorHex = hex;
    _changed();
  }

  void setSecondaryColorHex(String hex) {
    secondaryColorHex = hex;
    _changed();
  }

  void togglePin(StyleID value) {
    if (pinned.contains(value)) {
      pinned = pinned.where((s) => s != value).toList();
    } else {
      pinned = [...pinned, value];
    }
    _changed();
  }

  void resetColors() {
    textColorHex = '#FFFFFF';
    highlightColorHex = '#FFD60A';
    secondaryColorHex = '#8E8E93';
    _changed();
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'style': style.name,
        'pinned': pinned.map((s) => s.name).toList(),
        'textScale': textScale,
        'font': font.name,
        'matchAlbum': matchAlbum,
        'colorMatch': colorMatch.name,
        'reduceMotion': reduceMotion,
        'haptics': haptics,
        'showPreviewAnimations': showPreviewAnimations,
        'quality': quality.name,
        'textColor': textColorHex,
        'highlightColor': highlightColorHex,
        'secondaryColor': secondaryColorHex,
      };

  void _save() {
    final path = _path;
    if (path == null) return;
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(toJson()), flush: true);
    } catch (_) {
      // Settings persistence must never break playback.
    }
  }

  void _load() {
    final path = _path;
    if (path == null) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map<String, dynamic>) return;
      enabled = data['enabled'] as bool? ?? enabled;
      style = StyleID.fromName(data['style'] as String? ?? style.name);
      final pinNames = data['pinned'];
      if (pinNames is List) {
        pinned = pinNames.map((e) => StyleID.fromName(e.toString())).toList();
      }
      textScale = ((data['textScale'] as num?)?.toDouble() ?? textScale).clamp(0.6, 1.6);
      font = LyricFontChoice.fromName(data['font'] as String? ?? font.name);
      matchAlbum = data['matchAlbum'] as bool? ?? matchAlbum;
      colorMatch = ColorMatch.values.firstWhere(
        (m) => m.name == data['colorMatch'],
        orElse: () => colorMatch,
      );
      reduceMotion = data['reduceMotion'] as bool? ?? reduceMotion;
      haptics = data['haptics'] as bool? ?? haptics;
      showPreviewAnimations = data['showPreviewAnimations'] as bool? ?? showPreviewAnimations;
      quality = PlaybackQuality.fromName(data['quality'] as String?);
      textColorHex = data['textColor'] as String? ?? textColorHex;
      highlightColorHex = data['highlightColor'] as String? ?? highlightColorHex;
      secondaryColorHex = data['secondaryColor'] as String? ?? secondaryColorHex;
    } catch (_) {
      // Corrupt settings fall back to defaults.
    }
  }
}
