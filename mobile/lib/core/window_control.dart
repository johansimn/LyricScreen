import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Full screen, keep awake and always on top: the window behaviours the Mac app has. Desktop
/// runners answer `lyricscreen/window`; phones use the system UI mode for full screen. Every call
/// is safe where a platform has no answer.
class WindowControl {
  WindowControl._();

  static const MethodChannel _channel = MethodChannel('lyricscreen/window');
  static bool _awake = false;

  static bool get isDesktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  static bool get isPhone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Fills the screen (no title bar, taskbar or system bars) or restores the window.
  static Future<bool> setFullScreen(bool on) async {
    if (isPhone) {
      await SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
      return on;
    }
    try {
      return await _channel.invokeMethod<bool>('setFullScreen', on) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Keeps the display on while music plays (Mac: "Keep the screen awake"). Repeated calls with
  /// the same value are free.
  static Future<void> keepAwake(bool on) async {
    if (on == _awake) return;
    _awake = on;
    try {
      await _channel.invokeMethod<void>('keepAwake', on);
    } on MissingPluginException {
      // No native side (tests, unsupported platforms).
    } on PlatformException {
      // Ignored: staying awake is a courtesy.
    }
  }

  /// Keeps the window above others (a desktop stand-in for the Mac's lock-screen overlay).
  static Future<void> setAlwaysOnTop(bool on) async {
    try {
      await _channel.invokeMethod<void>('setAlwaysOnTop', on);
    } on MissingPluginException {
      // Not on this platform.
    } on PlatformException {
      // Ignored.
    }
  }
}
