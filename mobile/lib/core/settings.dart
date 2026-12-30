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

/// Playback effect detail target, matching BeatBorder's three quality tiers. Frame delivery is set
/// separately by [FrameRateLimit].
enum PlaybackQuality {
  batterySaver('Battery Saver', 'Lighter effects and textures', 30),
  balanced('Balanced', 'Balanced effect detail', 60),
  maximum('Maximum', 'Full effect detail and every layer', 120);

  const PlaybackQuality(this.title, this.detail, this.fps);
  final String title;
  final String detail;
  final int fps;

  static PlaybackQuality fromName(String? name) =>
      PlaybackQuality.values.firstWhere((q) => q.name == name, orElse: () => PlaybackQuality.maximum);
}

/// Frame-rate cap for the live stage and previews, matching the Mac app's FrameRateLimit.
/// Infinite follows the display's refresh rate with no software cap.
enum FrameRateLimit {
  fps30('30', 30, '30 fps'),
  fps60('60', 60, '60 fps'),
  fps75('75', 75, '75 fps'),
  fps90('90', 90, '90 fps'),
  fps100('100', 100, '100 fps'),
  fps120('120', 120, '120 fps'),
  fps144('144', 144, '144 fps'),
  fps165('165', 165, '165 fps'),
  fps180('180', 180, '180 fps'),
  fps240('240', 240, '240 fps'),
  fps360('360', 360, '360 fps'),
  fps480('480', 480, '480 fps'),
  infinite('infinite', null, 'Infinite');

  const FrameRateLimit(this.storageKey, this.fps, this.title);
  final String storageKey;
  final int? fps;
  final String title;

  String get detail {
    final rate = fps;
    if (rate != null) return 'Cap the stage at $rate fps, up to your display\'s refresh rate.';
    return "Use your display's full refresh rate, with no software cap.";
  }

  /// Minimum time between published frames, or null for Infinite (every display vsync).
  Duration? get frameInterval => fps == null ? null : Duration(microseconds: (1000000 / fps!).round());

  static FrameRateLimit fromStorage(String? key) =>
      FrameRateLimit.values.firstWhere((r) => r.storageKey == key, orElse: () => FrameRateLimit.infinite);
}

/// Resolution target for the live stage. Presets set a maximum long edge; Native uses the display's
/// own physical resolution. Gallery previews stay at display resolution.
enum RenderResolution {
  native('Display (Native)', null, null, null),
  p360('360p', 640, 640, 360),
  p480('480p', 854, 854, 480),
  p720('720p', 1280, 1280, 720),
  p1080('1080p', 1920, 1920, 1080),
  k2('2K', 2560, 2560, 1440),
  k4('4K', 3840, 3840, 2160),
  k5('5K', 5120, 5120, 2880),
  k6('6K', 6016, 6016, 3384),
  k8('8K', 7680, 7680, 4320);

  const RenderResolution(this.title, this.longEdge, this.pixelWidth, this.pixelHeight);
  final String title;
  final int? longEdge;
  final int? pixelWidth;
  final int? pixelHeight;

  String get pixelSize => pixelWidth == null ? '' : '$pixelWidth × $pixelHeight';

  String get detail {
    final size = pixelSize;
    if (size.isNotEmpty) return 'Render the live stage at up to $size. Higher targets use more GPU memory.';
    return "Display (Native): use the display's full native resolution for the live stage.";
  }

  /// Layout scale for the stage so its effective canvas matches the chosen pixel long edge.
  /// Returns 1 for Native or invalid input; clamped so extreme presets stay bounded.
  double layoutFactor({required double width, required double height, required double devicePixelRatio}) {
    final edge = longEdge;
    if (edge == null) return 1;
    final logicalLong = width > height ? width : height;
    final physicalLong = logicalLong * devicePixelRatio;
    if (!(physicalLong > 0)) return 1;
    return (edge / physicalLong).clamp(0.2, 8.0).toDouble();
  }

  static RenderResolution fromName(String? name) {
    final key = name?.trim().toLowerCase();
    if (key == null || key.isEmpty) return RenderResolution.native;
    const aliases = {
      'native': 'native',
      'display': 'native',
      '360p': 'p360',
      '480p': 'p480',
      '720p': 'p720',
      '1080p': 'p1080',
      '2k': 'k2',
      '4k': 'k4',
      '5k': 'k5',
      '6k': 'k6',
      '8k': 'k8',
    };
    final target = aliases[key] ?? key;
    for (final r in RenderResolution.values) {
      if (r.name.toLowerCase() == target || r.title.toLowerCase() == key) return r;
    }
    return RenderResolution.native;
  }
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
  PlaybackQuality quality = PlaybackQuality.maximum;
  FrameRateLimit frameRateLimit = FrameRateLimit.infinite;
  RenderResolution resolution = RenderResolution.native;
  String textColorHex = '#FFFFFF';
  String highlightColorHex = '#FFD60A';
  String secondaryColorHex = '#8E8E93';

  /// Follow the song playing in Spotify, Apple Music or any app that reports to the system's
  /// media controls (the Mac follows Spotify and Apple Music). Off plays the demo and searches.
  bool followPlayers = true;

  /// Keep the display awake while music plays (Mac: "Keep the screen awake").
  bool keepAwake = true;

  /// Desktop: keep the window above other windows (the nearest thing to the Mac's lock-screen
  /// lyrics on systems that let no app draw there).
  bool alwaysOnTop = false;

  /// The first-launch walkthrough has been seen.
  bool onboarded = false;

  RGBA get manualText => rgbaFromHex(textColorHex);
  RGBA get manualHighlight => rgbaFromHex(highlightColorHex);
  RGBA get manualSecondary => rgbaFromHex(secondaryColorHex);

  LyricColors get manualColors =>
      LyricColors(text: manualText, highlight: manualHighlight, secondary: manualSecondary);

  /// Manual Color match (or album matching off) uses the picked colors instead of album art.
  bool get usesManualColors => !matchAlbum || colorMatch == ColorMatch.manual;

  /// Backdrop derived from the manual colors, dark for light text and light for dark text.
  AlbumBackground get manualBackground {
    double luminance(RGBA c) =>
        0.2126 * srgbToLinear(c.r) + 0.7152 * srgbToLinear(c.g) + 0.0722 * srgbToLinear(c.b);
    final lightBackdrop = luminance(manualText) < 0.45;
    final base = lightBackdrop ? RGBA.white : const RGBA(0.045, 0.05, 0.065);
    final shadow = base.mix(manualHighlight, lightBackdrop ? 0.10 : 0.06).withAlpha(1);
    final surface = base.mix(manualHighlight, lightBackdrop ? 0.18 : 0.18).withAlpha(1);
    final light = surface
        .mix(manualSecondary, 0.22)
        .mix(manualHighlight, lightBackdrop ? 0.22 : 0.32)
        .withAlpha(1);
    return AlbumBackground(shadow: shadow, surface: surface, light: light);
  }

  AlbumPalette get manualPalette => AlbumPalette(lyrics: manualColors, background: manualBackground);

  /// Lyrics colours for the window and live stage: album palette when matching, else Manual.
  LyricColors colorsFor(AlbumPalette? palette) =>
      usesManualColors || palette == null ? manualColors : palette.lyrics;

  /// Album backdrop when matching. Manual Color match uses the palette derived from the chosen
  /// colors; album matching off keeps the style backdrop.
  AlbumBackground? backdropFor(AlbumPalette? palette) {
    if (!matchAlbum) return null;
    if (colorMatch == ColorMatch.manual) return manualBackground;
    return palette?.background;
  }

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
    final v = value.clamp(0.5, 1.5);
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

  void setFrameRateLimit(FrameRateLimit value) {
    if (frameRateLimit == value) return;
    frameRateLimit = value;
    _changed();
  }

  void setResolution(RenderResolution value) {
    if (resolution == value) return;
    resolution = value;
    _changed();
  }

  void setFollowPlayers(bool value) {
    if (followPlayers == value) return;
    followPlayers = value;
    _changed();
  }

  void setKeepAwake(bool value) {
    if (keepAwake == value) return;
    keepAwake = value;
    _changed();
  }

  void setOnboarded(bool value) {
    if (onboarded == value) return;
    onboarded = value;
    _changed();
  }

  void setAlwaysOnTop(bool value) {
    if (alwaysOnTop == value) return;
    alwaysOnTop = value;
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
        'frameRateLimit': frameRateLimit.storageKey,
        'resolution': resolution.name,
        'textColor': textColorHex,
        'highlightColor': highlightColorHex,
        'secondaryColor': secondaryColorHex,
        'followPlayers': followPlayers,
        'keepAwake': keepAwake,
        'alwaysOnTop': alwaysOnTop,
        'onboarded': onboarded,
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
        pinned = pinNames.where((e) => e.toString() != 'stainedGlass').map((e) => StyleID.fromName(e.toString())).toList();
      }
      textScale = ((data['textScale'] as num?)?.toDouble() ?? textScale).clamp(0.5, 1.5);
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
      frameRateLimit = FrameRateLimit.fromStorage(data['frameRateLimit'] as String?);
      resolution = RenderResolution.fromName(data['resolution'] as String?);
      textColorHex = data['textColor'] as String? ?? textColorHex;
      highlightColorHex = data['highlightColor'] as String? ?? highlightColorHex;
      secondaryColorHex = data['secondaryColor'] as String? ?? secondaryColorHex;
      followPlayers = data['followPlayers'] as bool? ?? followPlayers;
      keepAwake = data['keepAwake'] as bool? ?? keepAwake;
      alwaysOnTop = data['alwaysOnTop'] as bool? ?? alwaysOnTop;
      onboarded = data['onboarded'] as bool? ?? onboarded;
    } catch (_) {
      // Corrupt settings fall back to defaults.
    }
  }
}
