import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/settings.dart';
import 'state/lyric_controller.dart';
import 'ui/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final settingsPath = '${support.path}/settings.json';
  runApp(LyricScreenApp(settings: AppSettings(settingsPath: settingsPath)));
}

/// Root widget. Tests can pass an in-memory [AppSettings] and deterministic [LyricController].
class LyricScreenApp extends StatefulWidget {
  const LyricScreenApp({super.key, this.settings, this.controller});

  final AppSettings? settings;
  final LyricController? controller;

  @override
  State<LyricScreenApp> createState() => _LyricScreenAppState();
}

class _LyricScreenAppState extends State<LyricScreenApp> {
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
  }

  @override
  void dispose() {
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
      home: HomeShell(settings: _settings, controller: _controller),
    );
  }
}
