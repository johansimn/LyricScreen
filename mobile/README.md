# LyricScreen Mobile

A standalone Flutter app for **Android** and **iOS**: word-by-word lyrics, all 35 LyricScreen
styles, LRCLIB timed-lyrics search, album-colour palettes, quality modes, and a precise demo playback clock.

This is the mobile companion to the macOS LyricScreen app. It runs on its own: no backend, account
or API key is needed. Built-in demo tracks work offline; LRCLIB search needs a network connection.

## What works

- **Word-by-word lyrics.** Each word lights as the song clock reaches it. Line-timed lyrics get
  local word timing from syllables, punctuation and local pace; plain lyrics stay as a readable page.
- **All 35 styles** from the Mac app, adapted for phone screens: Kinetic Type, Motion Scenes, Phone
  Screens, Visualizers and Showpieces, with a filterable gallery and live previews. The Showpieces
  are Construction, Cables, Hyperspace, Flame, Origami and Mosaic; Constellation, Web, Dot Matrix,
  Stardust, Ink, Aurora and Orbit use dedicated upper-tier renderers.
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
  font, playback quality, reduce motion, preview animation and haptics. Settings are saved locally.
- **Responsive phone layout** with a dark, glassy interface and a four-tab shell: Live, Styles,
  Search and Settings.

## Platform limits

- **iOS** does not allow an app to draw over other apps or capture Spotify/Apple Music audio. This
  build is a standalone lyric player and LRCLIB browser; it cannot be a system-wide overlay.
- **Android** can draw overlays with extra permissions, but system media-control sync is not enabled
  in this build. The demo player and LRCLIB search work on both platforms.
- The macOS-only lock-screen overlay, Core Audio process tap, local speech generation and Apple
  Events player integration are not part of this mobile build.

## Status

- **Android:** debug APK builds successfully; 81 unit and widget tests pass.
- **iOS:** the Flutter iOS project is included, but it was not built here because this Mac has no
  full Xcode. Build it on a Mac with Xcode and CocoaPods.
- The app was not run on a phone or emulator in this workspace, so the live UI is not visually
  verified on a device.

## Run

Use Flutter 3.50 or newer.

```sh
flutter pub get
flutter run                 # connected phone or simulator
flutter test                # unit and widget tests
flutter analyze
```

Build an Android debug APK:

```sh
flutter build apk --debug
```

Build for iOS on a Mac with full Xcode and CocoaPods:

```sh
flutter build ios --no-codesign
```

## Tests

- `test/album_colors_test.dart` — palette checks for all three modes, contrast floors, BeatBorder
  hues, white-cover accents, pure white/black preservation and fallback.
- `test/word_timing_test.dart` — line-to-word distribution, punctuation, CJK, onset refinement.
- `test/models_test.dart` — word reveal progress and line lookup.
- `test/lrc_test.dart` — LRC, enhanced word tags, offsets and LRCLIB Lyricsfile parsing.
- `test/lrclib_test.dart` — record matching, search, cache, retries and offline fallback.
- `test/playback_clock_test.dart` — jitter, drift confirmation, slewing, seeks and frame guard.
- `test/style_catalog_test.dart` — all 35 styles, five families, blurbs and backdrops.
- `test/effects/` — dedicated widget tests for the 13 new or rebuilt effects: Construction, Cables,
  Hyperspace, Flame, Origami, Mosaic, Constellation, Web, Dot Matrix, Stardust, Ink, Aurora and Orbit.
- `test/widget_test.dart` — live stage, style gallery, settings, quality persistence, search flow,
  error/retry, all 35 styles render, and settings persistence.

## Structure

```
lib/core/       models, LRC/LRCLIB parsing, word timing, playback clock, OKLab palettes, settings
lib/state/      LyricController: demo player, search results, palette and clock
lib/ui/         app shell, live stage, 35 style renderers, gallery, search, settings
test/           unit and widget tests
android/ ios/   Flutter platform projects
```
