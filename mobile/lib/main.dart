import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/apple_assets.dart';
import 'core/audio_route.dart';
import 'core/now_playing.dart';
import 'core/settings.dart';
import 'core/window_control.dart';
import 'state/lyric_controller.dart';
import 'ui/main_window.dart';
import 'ui/styles/district_geography.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DistrictGeography.registerLicense();
  await AppleAssets.loadFonts();
  final support = await getApplicationSupportDirectory();
  final settingsPath = '${support.path}/settings.json';
  runApp(LyricScreenApp(settings: AppSettings(settingsPath: settingsPath), followPlayers: true));
}

/// Root widget. Tests can pass an in-memory [AppSettings] and deterministic [LyricController].
class LyricScreenApp extends StatefulWidget {
  const LyricScreenApp({super.key, this.settings, this.controller, this.followPlayers = false});

  final AppSettings? settings;
  final LyricController? controller;

  /// Follow the system's now-playing session (the app does; widget tests keep the demo).
  final bool followPlayers;

  @override
  State<LyricScreenApp> createState() => _LyricScreenAppState();
}

class _LyricScreenAppState extends State<LyricScreenApp> with WidgetsBindingObserver {
  late final AppSettings _settings;
  late final LyricController _controller;
  late final bool _ownsSettings;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsSettings = widget.settings == null;
    _ownsController = widget.controller == null;
    _settings = widget.settings ?? AppSettings.memory();
    _controller = widget.controller ?? LyricController(settings: _settings);
    if (widget.followPlayers) _controller.attachPlayers(PlayerSource.forPlatform());
    if (widget.followPlayers) AudioRoute.watch((s) => _controller.deviceLatency = s);
    _controller.addListener(_syncAwake);
    _settings.addListener(_syncAwake);
    WidgetsBinding.instance.addObserver(this);
    _syncAwake();
  }

  /// Keeps the screen awake while music plays, as the Mac does when asked to.
  void _syncAwake() {
    WindowControl.keepAwake(_settings.keepAwake && _controller.playing);
    if (_settings.alwaysOnTop != _onTop) {
      _onTop = _settings.alwaysOnTop;
      WindowControl.setAlwaysOnTop(_onTop);
    }
  }

  bool _onTop = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the system settings page where the user may have allowed access.
    if (state == AppLifecycleState.resumed) _controller.refreshAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_syncAwake);
    _settings.removeListener(_syncAwake);
    WindowControl.keepAwake(false);
    if (_ownsController) _controller.dispose();
    if (_ownsSettings) _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF8CB4FF),
      brightness: Brightness.dark,
    ).copyWith(surface: const Color(0xFF080B11));
    return MaterialApp(
      title: 'LyricScreen',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF05070B),
        dividerColor: Colors.white.withValues(alpha: 0.08),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          indicatorColor: Colors.white.withValues(alpha: 0.12),
          labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ),
      ),
      home: MainWindow(settings: _settings, controller: _controller),
    );
  }
}
