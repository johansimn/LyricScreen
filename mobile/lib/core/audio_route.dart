import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The output device's delay (iOS: AirPods ~0.15-0.25 s), as the Mac's OutputLatency: the clock
/// lights words that much later so they match what's heard, not what the player has sent.
class AudioRoute {
  AudioRoute._();

  static const _channel = MethodChannel('lyricscreen/audio_route');

  /// Calls [onChange] with the current delay now and whenever the audio route changes.
  static Future<void> watch(void Function(double seconds) onChange) async {
    if (kIsWeb || !Platform.isIOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChange((call.arguments as num?)?.toDouble() ?? 0);
    });
    try {
      onChange((await _channel.invokeMethod<num>('outputLatency'))?.toDouble() ?? 0);
    } on MissingPluginException {
      // No native side (tests).
    } on PlatformException {
      // Unknown: no compensation.
    }
  }
}
