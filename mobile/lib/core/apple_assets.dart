import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:material_ui/material_ui.dart' show Icons, IconData;
import 'package:flutter/services.dart';

import 'symbol_matcher.dart';

/// Apple's own fonts and SF Symbols, read from the iPhone while the app runs (`AppleAssetsBridge`
/// in the iOS runner). They can't ship inside the app, but every iPhone has them, so on iOS the
/// styles draw the same SF Rounded, New York, SF Mono and symbols as the Mac. Everywhere else
/// nothing loads and the styles keep their stand-ins.
class AppleAssets {
  AppleAssets._();

  static const _channel = MethodChannel('lyricscreen/apple_assets');

  static bool get available => !kIsWeb && Platform.isIOS;

  /// Families registered from the phone's own fonts.
  static final Set<String> loadedFamilies = {};

  /// The family each system design is registered under: the names the styles already ask for.
  static const fontFamilies = {'SF Pro Rounded': 'rounded', 'New York': 'serif', 'SF Mono': 'monospaced'};

  /// Registers SF Pro Rounded, New York and SF Mono with Flutter. Call before the first frame:
  /// text laid out before a family loads would keep the fallback face.
  static Future<void> loadFonts() async {
    if (!available) return;
    await Future.wait(fontFamilies.entries.map((e) async {
      try {
        final bytes = await _channel.invokeMethod<Uint8List>('systemFont', e.value);
        if (bytes == null || bytes.isEmpty) return;
        final loader = FontLoader(e.key)..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
        loadedFamilies.add(e.key);
        if (kDebugMode) debugPrint('LyricScreen: loaded ${e.key} from this iPhone (${bytes.length} bytes)');
      } on MissingPluginException {
        // No native side (tests): keep the stand-ins.
      } on PlatformException {
        // This iPhone didn't hand the font over: keep the stand-in.
      }
    }));
  }
}

/// One SF Symbol rendered white with its hierarchical layers; sizes are in points at
/// [SymbolImages.renderSize].
class SymbolImage {
  const SymbolImage(this.image, this.width, this.height, this.baseline);
  final ui.Image image;
  final double width, height, baseline;
}

/// SF Symbols as images, rendered once per name and weight by the iPhone and tinted when drawn.
/// [draw] returns false until a symbol has arrived (a few milliseconds after it's first asked
/// for) or when this platform has none, so callers keep their Material stand-in for that frame.
class SymbolImages {
  SymbolImages._();

  static const _channel = MethodChannel('lyricscreen/apple_assets');

  /// The point size symbols are rendered at; [draw] scales from it.
  static const renderSize = 96.0;
  static const _scale = 3.0;

  static final Map<String, SymbolImage?> _cache = {};
  static final Set<String> _pending = {};

  /// Bumps when a symbol arrives, for painters that don't repaint every frame.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static String _key(String name, int weight, bool hierarchical) => '$name|$weight|${hierarchical ? 'h' : 'm'}';

  /// The rendered symbol, or null while it loads (the load starts on the first ask).
  static SymbolImage? get(String name, {int weight = 400, bool hierarchical = true}) {
    if (!AppleAssets.available) return null;
    final key = _key(name, weight, hierarchical);
    if (_cache.containsKey(key)) return _cache[key];
    if (_pending.add(key)) unawaited(_load(name, weight, hierarchical, key));
    return null;
  }

  /// Starts loading symbols a style is about to draw.
  static void preload(Iterable<String?> names, {int weight = 400, bool hierarchical = true}) {
    for (final n in names) {
      if (n != null) get(n, weight: weight, hierarchical: hierarchical);
    }
  }

  static Future<void> _load(String name, int weight, bool hierarchical, String key) async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('symbol', {
        'name': name,
        'size': renderSize,
        'weight': weight,
        'scale': _scale,
        'hierarchical': hierarchical,
      });
      final png = m?['png'];
      if (m == null || png is! Uint8List) {
        _cache[key] = null;
        return;
      }
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      _cache[key] = SymbolImage(
        frame.image,
        (m['width'] as num).toDouble(),
        (m['height'] as num).toDouble(),
        (m['baseline'] as num?)?.toDouble() ?? 0,
      );
    } on MissingPluginException {
      _cache[key] = null;
    } on PlatformException {
      _cache[key] = null;
    } finally {
      _pending.remove(key);
      revision.value++;
    }
  }

  /// Draws [name] as text of point size [size] would show it (`Text(Image(systemName:))` with
  /// `.font(.system(size:))`), centred on [centre] and tinted [color], keeping its lighter
  /// secondary layers unless [hierarchical] is off. Returns false when the symbol isn't ready, so the
  /// caller draws its stand-in.
  static bool draw(Canvas canvas, String? name, double size, Color color, Offset centre,
      {int weight = 400, bool hierarchical = true}) {
    if (name == null) return false;
    final s = get(name, weight: weight, hierarchical: hierarchical);
    if (s == null) return false;
    final k = size / renderSize;
    final dst = Rect.fromCenter(center: centre, width: s.width * k, height: s.height * k);
    final src = Rect.fromLTWH(0, 0, s.image.width.toDouble(), s.image.height.toDouble());
    canvas.drawImageRect(
      s.image,
      src,
      dst,
      Paint()
        ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn)
        ..filterQuality = FilterQuality.medium
        ..isAntiAlias = true,
    );
    return true;
  }
}

/// The SF Symbol the Mac draws where the phone's styles use [icon]: Messages' cards and the
/// symbol lexicon's stand-ins.
String? sfSymbolFor(IconData icon) => _sfForMaterial[icon] ?? _lexiconReverse()[icon];

final Map<IconData, String> _sfForMaterial = {
  Icons.flight: 'airplane',
  Icons.map: 'map.fill',
  Icons.location_on: 'mappin.and.ellipse',
  Icons.confirmation_number: 'ticket.fill',
  Icons.inventory_2: 'shippingbox.fill',
  Icons.coffee: 'cup.and.saucer.fill',
  Icons.restaurant: 'fork.knife',
  Icons.music_note: 'music.note',
  Icons.palette: 'paintpalette.fill',
  Icons.text_format: 'textformat',
  Icons.photo: 'photo.fill',
  Icons.lock: 'lock.fill',
  Icons.star: 'star.fill',
  Icons.smart_display: 'play.rectangle.fill',
  Icons.link: 'link',
  Icons.thunderstorm: 'cloud.bolt.rain.fill',
  Icons.umbrella: 'cloud.rain.fill',
  Icons.ac_unit: 'cloud.snow.fill',
  Icons.thermostat: 'thermometer.sun.fill',
  Icons.air: 'wind',
  Icons.dehaze: 'cloud.fog.fill',
  Icons.cloud: 'cloud.fill',
  Icons.wb_sunny: 'sun.max.fill',
  Icons.north_east: 'arrow.up.right',
  Icons.favorite: 'heart.fill',
  Icons.auto_awesome: 'sparkles',
};

Map<IconData, String>? _reverse;
Map<IconData, String> _lexiconReverse() => _reverse ??= {
      for (final e in materialSymbolEntries) e.value: e.key,
    };
