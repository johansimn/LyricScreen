# LyricScreen Mobile & Desktop

A standalone Flutter app for **Android**, **iOS**, **Windows** and **Linux**: word-by-word lyrics,
all 38 LyricScreen styles, LRCLIB timed-lyrics search, album-colour palettes, quality modes, and a
precise demo playback clock.

This is the cross-platform companion to the macOS LyricScreen app. It runs on its own: no backend,
account or API key is needed. Built-in demo tracks work offline; LRCLIB search needs a network
connection.

## What works

- **Word-by-word lyrics.** Each word lights as the song clock reaches it. Line-timed lyrics get
  local word timing from syllables, punctuation and local pace; plain lyrics stay as a readable page.
- **All 38 styles** in the same order, families, titles, descriptions and signature backdrops as
  the Mac version: Kinetic Type, Motion Scenes, Phone Screens, Visualizers and Showpieces, with a
  filterable gallery and live previews. The nine Showpieces are Construction, Snakes, Hyperspace,
  Flame, Origami, Mosaic, DJ Booth, Darts and Cooking; Constellation, Web, Dot Matrix, Stardust, Ink,
  Aurora and Orbit also use dedicated upper-tier renderers.
- **DJ Booth, Darts and Cooking** match the Mac Showpieces: DJ Booth puts the lyrics on a backlit
  booth screen above a live DJ, decks, speakers, lasers and a jumping crowd; Darts prints each line
  along the barrel of a giant steel-tip dart that arcs into a 20-sector dartboard with score pops
  and stuck-dart markers; Cooking follows a five-stage steak dinner (season, sear, slice, plate,
  serve) with a stage HUD and a dark caption plate.
- **LRCLIB search.** Search by song or artist, see word/line/text timing badges, and tap a result to
  load it on the live stage. Results are cached on disk for replay.
- **Demo tracks.** Four built-in songs with generated cover art and palettes, so the app is useful
  without a network or music account.
- **True Match, Vibrant and True Whites & Blacks album colours.** The same OKLab hue shaping and
  4.5:1 readability floor as LyricScreen and BeatBorder on Mac, plus pure white and pure black
  colour presets. The stage, style gallery and settings preview use the same palette and backdrop.
- **Playback quality.** Battery Saver targets 30 fps, Balanced targets 60 fps and Maximum targets up
  to 120 fps when the display allows. Quality is saved with the other settings.
- **Settings.** Album matching, colour mode, custom text/highlight/secondary colours, text size,
  font, playback quality, reduce motion, preview animation and haptics. Settings are saved locally
  on every platform.
- **Responsive layout** with a dark, glassy interface and a four-tab shell: Live, Styles, Search
  and Settings. Windows and Linux open in a desktop window titled LyricScreen.

## Platform support

| Platform | Project | Build here | Notes |
|---|---|---|---|
| Android | `android/` | `flutter build apk` | Standalone player. System overlay and media-control sync are not enabled. |
| iOS | `ios/` | Not built (no full Xcode here) | Standalone player. Apps cannot draw over other apps or capture audio. |
| Windows | `windows/` | Built by the GitHub Actions workflow | `LyricScreen.exe`; native runner is not compiled on this Mac. |
| Linux | `linux/` | Built by the GitHub Actions workflow | `lyricscreen` bundle; native runner is not compiled on this Mac. |

The macOS-only lock-screen overlay, Core Audio process tap, local speech generation and Apple
Events player integration are not part of this cross-platform build. Windows, Linux, Android and
iOS versions are standalone lyric players and LRCLIB browsers.

## Status

- **Shared Dart code:** `flutter analyze` is clean and the full test suite passes (84 tests),
  including all 38 styles, the three new Showpiece stages at preview and phone sizes, and reduce
  motion.
- **Android:** release APK is built from this tree and attached to the GitHub release.
- **Windows and Linux:** desktop runner projects are included, customised with the LyricScreen name
  and desktop window sizes, and built on GitHub Actions. They were not compiled in this workspace.
- **iOS:** the Flutter iOS project is included, but it was not built here because this Mac has no
  full Xcode. Build it on a Mac with Xcode and CocoaPods.
- The app was not run on a phone or emulator in this workspace.

## Run

Use Flutter 3.50 or newer.

```sh
flutter pub get
flutter run                 # connected phone, emulator or desktop device
flutter test                # unit and widget tests
flutter analyze
```

Build for each platform:

```sh
flutter build apk --release          # Android
flutter build ios --no-codesign      # iOS (needs full Xcode and CocoaPods)
flutter build windows --release      # Windows (run on Windows)
flutter build linux --release        # Linux (run on Linux with GTK 3 dev packages)
```

## Tests

- `test/album_colors_test.dart` — palette checks for all three modes, contrast floors, BeatBorder
  hues, white-cover accents, pure white/black preservation and fallback.
- `test/word_timing_test.dart` — line-to-word distribution, punctuation, CJK, onset refinement.
- `test/models_test.dart` — word reveal progress and line lookup.
- `test/lrc_test.dart` — LRC, enhanced word tags, offsets and LRCLIB Lyricsfile parsing.
- `test/lrclib_test.dart` — record matching, search, cache, retries and offline fallback.
- `test/playback_clock_test.dart` — jitter, drift confirmation, slewing, seeks and frame guard.
- `test/style_catalog_test.dart` — all 38 styles, five families, blurbs and backdrops.
- `test/effects/` — dedicated widget tests for the 16 rebuilt effects: Construction, Cables,
  Hyperspace, Flame, Origami, Mosaic, DJ Booth, Darts, Cooking, Constellation, Web, Dot Matrix,
  Stardust, Ink, Aurora and Orbit.
- `test/widget_test.dart` — live stage, style gallery, settings, quality persistence, search flow,
  error/retry, all 38 styles render, and settings persistence.

## Structure

```
lib/core/       models, LRC/LRCLIB parsing, word timing, playback clock, OKLab palettes, settings
lib/state/      LyricController: demo player, search results, palette and clock
lib/ui/         app shell, live stage, 38 style renderers, gallery, search, settings
test/           unit and widget tests
android/ ios/ windows/ linux/   Flutter platform projects
```

## GitHub Actions

`.github/workflows/build.yml` runs analysis and tests, then builds release artifacts for Android,
Windows and Linux and uploads them as workflow artifacts.
