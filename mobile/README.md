# LyricScreen Mobile & Desktop

LyricScreen for **Windows**, **iOS**, **Linux** and **Android**: it follows the song your music
player reports and lights each word as it is sung, in all 41 LyricScreen styles, with LRCLIB timed
lyrics, album-cover colours, Full Screen Lyrics, frame-rate and resolution presets, a GitHub
updater and a precise playback clock.

This is the cross-platform twin of the macOS LyricScreen app. No backend, account or API key is
needed. Built-in demo tracks work offline; lyrics for the song playing come from LRCLIB.

## Following the player

| Platform | What it follows | Access |
|---|---|---|
| Windows | Anything in the Windows media controls (Spotify, Apple Music, Media Player, browsers) | None needed |
| iOS | The Music app (iOS shares no other player) | Media library, asked once |
| Linux | Any MPRIS player (Spotify, Rhythmbox, browsers) | None needed |
| Android | Active media sessions (Spotify, YouTube Music, others) | Notification access, allowed once |

Like the Mac app it prefers the player that is playing, resets the per-song timing nudge on a new
song, takes the palette from the real cover, and sends play/pause, next, previous and seeks back to
the player. "Follow what's playing" in Settings turns it off to use the demo and search instead.

## What works

- **Word-by-word lyrics.** Each word lights as the song clock reaches it. Line-timed lyrics get
  local word timing from syllables, punctuation and local pace; plain lyrics distribute across the
  song so every effect still runs cleanly.
- **All 41 styles** in the same order, families, titles, descriptions and signature backdrops as
  the Mac version: Kinetic Type, Motion Scenes, Phone Screens, Visualizers and Showpieces, with a
  filterable gallery and live previews. The eleven Showpieces are Construction, Cables, Hyperspace,
  Flame, Origami, Mosaic, DJ Booth, Darts, Slime, Cereal and Stained Glass; Constellation, Web,
  Departures, Stardust, Ink, Aurora and Orbit also use dedicated upper-tier renderers.
- **Cables, DJ Booth, Darts, Slime, Mosaic, Cereal and Stained Glass** match the Mac Showpieces:
  Cables stacks dense industrial cable strata that bow and part into negative-space cutouts shaped
  directly into the glowing words; DJ Booth puts the lyrics on a backlit booth screen above a live DJ,
  decks, speakers, lasers and a rim-lit crowd of jumping silhouettes; Darts throws word darts onto an
  angled board with every line's final word hitting the bullseye; Slime forms each word from a pool at
  the center of the screen and melts the letters back into it as the line ends; Mosaic builds each word
  from glass tiles that fan out from the center and fold back; Cereal letters rise through the milk,
  float as they're sung and sink beneath the surface; Stained Glass flies jewel-glass shards in and
  solders them into each word, lets light pour through as it's sung, then cracks and shatters the line.
  Constellation lights each sung word's star at the tip of a growing constellation, with the word
  written beside it like a star-chart label.
- **Performance and updates.** Frame-rate presets from 30 fps to 480 fps or Infinite, resolution
  presets from 360p to 8K, and a built-in GitHub updater.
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
| Windows | `windows/` | GitHub Actions | `LyricScreen.exe`; media session reader in `windows/runner/media_session.cpp` (C++/WinRT). |
| iOS | `ios/` | GitHub Actions (unsigned .ipa) | Follows the Music app; keeps the screen awake while playing. |
| Linux | `linux/` | GitHub Actions | `lyricscreen` bundle; MPRIS over D-Bus; GTK full screen and idle inhibit. |
| Android | `android/` | GitHub Actions | Notification-listener media sessions; immersive full screen; keep screen on. |

Not possible outside the Mac: lyrics on the lock screen (desktops get Full Screen Lyrics and Keep
the window on top instead), lining lyrics up by listening to the audio, and generating lyrics with
on-device speech recognition. Apple's fonts cannot ship with the app, so each platform uses its
closest installed face.

## Status

- **Shared Dart code:** `flutter analyze` is clean and the full test suite passes (113 tests
  including a chaos pass over all 41 styles plus the new Showpiece stages at preview and phone
  sizes and reduce motion).
- **Android:** the v1.1.25 release APK is built from this tree and attached to the GitHub release.
  Run `flutter build apk --release` from this tree to build it again.
- **Windows and Linux:** desktop runner projects are included and customised with the LyricScreen
  name and desktop window sizes. They were not compiled in this workspace.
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
- `test/style_catalog_test.dart` — all 41 styles, five families, blurbs and backdrops.
- `test/effects/` — dedicated widget tests for the effects: Construction, Cables, Hyperspace,
  Flame, Origami, Mosaic, DJ Booth, Darts, Slime, Cereal, Stained Glass, Constellation, Web,
  Departures, Stardust, Ink, Aurora and Orbit.
- `test/widget_test.dart` — live stage, style gallery, settings, quality persistence, search flow,
  error/retry, all 41 styles render, and settings persistence.

## Structure

```
lib/core/       models, LRC/LRCLIB parsing, word timing, playback clock, OKLab palettes, settings
lib/state/      LyricController: demo player, search results, palette and clock
lib/ui/         app shell, live stage, 41 style renderers, gallery, search, settings
test/           unit and widget tests
android/ ios/ windows/ linux/   Flutter platform projects
```
