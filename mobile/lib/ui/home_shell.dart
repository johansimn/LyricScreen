import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import '../state/lyric_controller.dart';
import 'live_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'styles_screen.dart';

/// Four-tab shell: Live stage, Styles gallery, LRCLIB Search and Settings.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.settings, required this.controller});

  final AppSettings settings;
  final LyricController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  void _select(int index) {
    if (_index == index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      LiveScreen(
        settings: widget.settings,
        controller: widget.controller,
        onOpenStyles: () => _select(1),
      ),
      StylesScreen(settings: widget.settings, controller: widget.controller),
      SearchScreen(
        settings: widget.settings,
        controller: widget.controller,
        onOpenLive: () => _select(0),
      ),
      SettingsScreen(settings: widget.settings, controller: widget.controller),
    ];
    return Scaffold(
      backgroundColor: const Color(0xFF05070B),
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < pages.length; i++)
            TickerMode(enabled: _index == i, child: pages[i]),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xF20B0F16),
          border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
        ),
        child: NavigationBar(
          key: const Key('app-navigation'),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          indicatorColor: Colors.white.withValues(alpha: 0.12),
          height: 66,
          selectedIndex: _index,
          onDestinationSelected: _select,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              key: Key('nav-live'),
              icon: Icon(Icons.graphic_eq_outlined),
              selectedIcon: Icon(Icons.graphic_eq_rounded),
              label: 'Live',
            ),
            NavigationDestination(
              key: Key('nav-styles'),
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label: 'Styles',
            ),
            NavigationDestination(
              key: Key('nav-search'),
              icon: Icon(Icons.search_rounded),
              label: 'Search',
            ),
            NavigationDestination(
              key: Key('nav-settings'),
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
