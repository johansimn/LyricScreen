// Frame dumper for comparing the phone with the Mac, style by style:
//
//   flutter run -t lib/dev/render_frames.dart -d <simulator or phone>
//
// Renders every style's real stage at the Mac render tool's song times, at a phone's Full Screen
// size and with the tool's ALBUM=blue colours, and writes PNGs to the app's Documents/frames.
// The Mac side is `CANVAS=440x956 SURFACE=fullScreen ALBUM=blue tools/render.sh <style> <dir> <t>`.
// Debug tool only: the app never runs it.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/album_colors.dart';
import '../core/apple_assets.dart';
import '../core/demo_content.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/style_catalog.dart';
import '../ui/lyric_stage.dart';

// --dart-define=CANVAS=956x440 for landscape; --dart-define=WALLPAPER=1 draws the styles over the
// render tool's lock-screen wallpaper instead of their own backdrop, to compare the styles alone.
final canvas = () {
  final d = const String.fromEnvironment('CANVAS', defaultValue: '440x956').split('x').map(double.parse).toList();
  return Size(d[0], d[1]);
}();
const wallpaper = bool.fromEnvironment('WALLPAPER');
const times = [2.6, 5.8, 12.6];

// tools/render/main.swift's "blue" album preset.
const colors = LyricColors(
  text: RGBA(0.92, 0.96, 1, 0.94),
  highlight: RGBA(0.42, 0.78, 1.0),
  secondary: RGBA(0.78, 0.88, 1, 0.40),
);
const background = AlbumBackground(
  shadow: RGBA(0.02, 0.05, 0.10),
  surface: RGBA(0.07, 0.20, 0.36),
  light: RGBA(0.55, 0.78, 0.98),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppleAssets.loadFonts();
  runApp(const _Dumper());
}

class _Dumper extends StatefulWidget {
  const _Dumper();
  @override
  State<_Dumper> createState() => _DumperState();
}

class _DumperState extends State<_Dumper> {
  final _boundary = GlobalKey();
  final _settings = AppSettings.memory();
  late final List<(StyleID, double)> _jobs;
  final List<String> _only = const String.fromEnvironment('STYLES').split(',').where((s) => s.isNotEmpty).toList();
  var _i = 0;

  @override
  void initState() {
    super.initState();
    _jobs = [
      for (final s in StyleID.values)
        if (_only.isEmpty || _only.contains(s.name))
          for (final t in times) (s, t),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  Future<void> _run() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/frames')..createSync(recursive: true);
    StyleID? last;
    for (_i = 0; _i < _jobs.length; _i++) {
      final (style, t) = _jobs[_i];
      setState(() {});
      // A style's first frame prepares (layouts, baked images, symbols); give it time to settle.
      final settle = style == last ? 2 : 24;
      for (var f = 0; f < settle; f++) {
        await WidgetsBinding.instance.endOfFrame;
        if (style != last) await Future<void>.delayed(const Duration(milliseconds: 60));
        setState(() {});
      }
      last = style;
      final ro = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await ro.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final name = '${style.name}-${t.toStringAsFixed(1)}.png';
      File('${dir.path}/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
      debugPrint('LyricScreen frames: $name');
    }
    debugPrint('LyricScreen frames done: ${dir.path}');
  }

  @override
  Widget build(BuildContext context) {
    final (style, t) = _jobs[_i.clamp(0, _jobs.length - 1)];
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MediaQuery(
        data: MediaQuery.of(context).copyWith(padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero, devicePixelRatio: 1),
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: RepaintBoundary(
            key: _boundary,
            child: Container(
              width: canvas.width,
              height: canvas.height,
              decoration: wallpaper
                  ? const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color.fromRGBO(20, 26, 51, 1), Color.fromRGBO(71, 36, 77, 1)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    )
                  : null,
              child: LyricStage(
                style: style,
                lyrics: StyleSample.lyrics,
                time: t,
                colors: colors,
                albumBackground: background,
                settings: _settings,
                duration: StyleSample.length,
                fullScreen: true,
                backdrop: !wallpaper,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
