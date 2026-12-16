# LyricScreen

Word-by-word lyrics of whatever you play in **Spotify** or **Apple Music** — in **full-screen
desktop mode**, **floating on your desktop**, or **over your Mac's lock screen** — each word
lighting up as it's sung, in 38 styles across 5 families, with local on-device lyric generation
for tracks that LRCLIB does not have timed lyrics for.

![LyricScreen word-by-word lyrics on the macOS lock screen in Visual style](docs/media/lyricscreen-hero.png)

## 4K recordings and screenshots

True **3840 × 2160** recordings rendered from the style engine at 30 fps (silent).

- **38 Styles Wall — 4K** ([MP4, 18 s](../../releases/download/v1.1.23/LyricScreen-38-Styles-Wall-4K.mp4)): every style animating together.
- **Showpieces — 4K** ([MP4, 31 s](../../releases/download/v1.1.23/LyricScreen-Showpieces-4K.mp4)): Construction, Snakes, Hyperspace, Flame, Origami, Mosaic, DJ Booth, Darts and Cooking.
- **All 38 Styles — 4K** ([MP4, 88 s](../../releases/download/v1.1.23/LyricScreen-38-Styles-4K.mp4)): every style full screen with its title and description.

[![LyricScreen 38 styles wall in 4K](docs/media/4k/lyricscreen-38-styles-wall-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-38-Styles-Wall-4K.mp4)

| DJ Booth | Darts |
|---|---|
| ![DJ Booth Showpiece in 4K](docs/media/4k/lyricscreen-dj-booth-4k.jpg) | ![Darts Showpiece in 4K](docs/media/4k/lyricscreen-darts-4k.jpg) |
| **Cooking** | **Flame** |
| ![Cooking Showpiece in 4K](docs/media/4k/lyricscreen-cooking-4k.jpg) | ![Flame Showpiece in 4K](docs/media/4k/lyricscreen-flame-4k.jpg) |
| **Mosaic** | **Constellation** |
| ![Mosaic Showpiece in 4K](docs/media/4k/lyricscreen-mosaic-4k.jpg) | ![Constellation in 4K](docs/media/4k/lyricscreen-constellation-4k.jpg) |

All screenshots are 3840 × 2160. Download the lossless PNG set: [LyricScreen-4K-Screenshots.zip](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip).

### 1080p walkthrough with sound

**Full Walkthrough — Lock Screen, Full Screen (`⌃⌘F`), 3D Osaka Map, Visualizers & Audio Sync** ([full 1080p MP4](../../releases/download/v1.1.22/LyricScreen-Full-Showcase.mp4))

https://github.com/user-attachments/assets/f817f86f-06c5-4e59-8186-5f5e28077c4e

![LyricScreen animated lock screen and full-screen lyrics demo](docs/media/lyricscreen-hero-demo.gif)

**Earlier 26-Style Reel — 1080p** ([full 1080p MP4](../../releases/download/v1.1.22/LyricScreen-26-Styles-Wall.mp4))

https://github.com/user-attachments/assets/b9eb4538-83ff-495d-95ec-ec37a76e8618

![LyricScreen animated reel across Kinetic Type, Motion Scenes, Phone Screens, and Visualizers](docs/media/lyricscreen-styles-reel.gif)

## Download

Grab **LyricScreen.zip** from the [latest release](../../releases/latest).

You need **macOS 26 (Tahoe) or newer** and **Spotify** or **Apple Music**.

1. Unzip it and drag **LyricScreen.app** into Applications.
2. Open it. macOS will say it can't check it for malware, because it isn't from the App Store or a
   paid Apple developer account. Click Done, open **System Settings → Privacy & Security**, scroll
   down and click **Open Anyway** next to LyricScreen. You only do this once.

## Phone and desktop (Android, iOS, Windows, Linux)

A Flutter companion app lives in [`mobile/`](mobile/README.md). It matches the Mac app's style
catalog 1:1: the same 38 styles in the same order, titles, families, descriptions and backdrops,
including the new DJ Booth, Darts and Cooking Showpieces and the Snakes (Cables) title. It has
word-by-word demo playback, LRCLIB search and cache, line-to-word timing, True Match / Vibrant /
True Whites & Blacks album palettes with the same readability floor, and Battery Saver / Balanced /
Maximum playback quality tiers.

- **Android:** the release APK builds and 86 tests pass, including a chaos pass over all 38 styles. Get it from the
  [v1.1.23 release](../../releases/download/v1.1.23/LyricScreen-Android.apk), or build it with
  `cd mobile && flutter build apk --release`.
- **Windows and Linux:** Flutter desktop projects are included with LyricScreen titles and desktop
  window sizes. Build them on the target system with `flutter build windows --release` or
  `flutter build linux --release`; they were not compiled on this Mac.
- **iOS:** the Flutter iOS project is included, but it was not built here because this Mac has no
  full Xcode. Build it on a Mac with Xcode: `cd mobile && flutter build ios --no-codesign`.
- **Platform limits:** iOS cannot draw over other apps or capture Spotify/Apple Music audio.
  Android, Windows and Linux do not have system-wide overlay or media-control sync in this build.
  The cross-platform app is a standalone lyric player and LRCLIB browser, while the Mac app keeps
  the lock-screen overlay, Core Audio tap, speech generation and Apple Events player sync.

See [`mobile/README.md`](mobile/README.md) for the full feature list, tests and build commands.

## Using it

- Open LyricScreen. The first time, it walks you through connecting your player (macOS asks once per
  player for permission to read what's playing).
- Pick a style in the window, start a song, and hit **Full Screen (`⌃⌘F`)** or lock your Mac (`⌃⌘Q`).
- The menu bar icon has the essentials: open the window, your pinned styles, lyrics on/off, keep the
  screen awake, show lyrics while unlocked, use the whole lock screen, text size and which displays
  show lyrics.
- **Full Screen Lyrics** (menu bar, the ⤢ button under the style in the window, or Control-Command-F in
  the window): the style takes over the whole display in its own full-screen Space, on its backdrop lit
  by the album colours. Lyrics and scenes scale to the display. Move the mouse for the controls; ← → change the style, Space plays / pauses, Esc
  leaves. With nothing playing it waits for Spotify or Apple Music.
- **Use the whole screen** (Lock Screen panel): lyrics fill the entire lock screen instead of the band
  between the clock and the password field.
- **Generate missing lyrics** (Live Lyrics panel / menu bar): when a track or browser/app stream has no
  LRCLIB lyrics, LyricScreen transcribes audio locally on your Mac with zero external uploads. If
  LRCLIB has plain (unsynced) words, those exact words, spelling, punctuation and line breaks are
  kept and the recognized audio is used only to time them (misheard or missed words are aligned
  and filled between the sung anchors). Without a reference, it still improves timing with vocal
  onsets and saves across pauses and short interruptions instead of throwing the take away.

![LyricScreen studio window, Audio Sync status popover, and Live Lyrics settings](docs/media/lyricscreen-window-and-sync.png)

## The 38 styles

| Family | Styles |
|---|---|
| Kinetic type (4) | Ship, Fisheye, Visual, Fisheye Visual |
| Motion scenes (7) | Codestyle, Codestyle Visual, Branches, Web, Constellation, Typeset, Typeset Inverted |
| Phone screens (5) | Messages, Money, Map, Japan 3D (Metal Osaka relief), Notifications |
| Visualizers (13) | Aurora, Ink, Neon, Dot Matrix, Vinyl, Stardust, Prism, Rain, Orbit, Scope, Liquid Glass, Halo, Spatial |
| Showpieces (9) | Construction, Snakes, Hyperspace, Flame, Origami, Mosaic, DJ Booth, Darts, Cooking |

![LyricScreen Kinetic Type, Motion Scenes, and Phone Screens style gallery](docs/media/lyricscreen-styles-kinetic-motion-phone.png)

![LyricScreen Visualizers gallery: Aurora, Ink, Neon, Dot Matrix, Vinyl, Stardust, Prism, Rain, Orbit, and Scope](docs/media/lyricscreen-styles-visualizers.png)

The newest Visualizers are **Liquid Glass**, a magnifying capsule of glass that rides the line and
settles on each word as it lights; **Halo**, living multi-colour ribbons that circle each sung word;
and **Spatial**, floating glass word tiles where the sung word lifts into focus like an Apple TV row.
The **Showpieces** family has nine full-stage effects: **Construction** raises buildings and lights
their windows into letters, **Snakes** (Cables) slithers glowing snakes into words, **Hyperspace**
flies through a wormhole with each new word large at the centre, **Flame** burns white-hot letters
that surge with the beat, **Origami** unfolds folded-paper facets and folds finished lines into a
crane, and **Mosaic** swirls glass tiles into each word. **DJ Booth** puts the lyrics on a backlit
screen above a live DJ, decks, lights and a jumping club crowd; **Darts** sends a giant lyric dart
arcing into a 20-sector dartboard with score pops and stuck markers; **Cooking** follows a full
steak dinner from seasoning and searing to slicing, plating and serving with wine and candlelight.
**Constellation**, **Web**, **Dot Matrix**, **Stardust**, **Ink**, **Aurora** and **Orbit** are
rebuilt with deeper lighting, motion and line hand-offs.

The window previews every style with sample text, so you can browse with no
music playing. With **Match the album cover** on, the window's stage and tiles use the same album
colors and backdrop as live playback. Size, font, colors (or **Color match**: True Match, Vibrant or
**True Whites & Blacks**, the same palette rules as BeatBorder, with pure `#FFFFFF` and `#000000`
swatches) and lock-screen options are in the panels along the
top. The player dots show a checklist of what LyricScreen sees, a per-song timing nudge, "Look again"
for lyrics and "Ask for permission again".

## How it works

![LyricScreen architecture and audio-synced timing pipeline](docs/media/lyricscreen-how-it-works.png)

- **Song and position:** Apple Events to Spotify / Music, addressed by process so a check never launches
  them, stamped at the round-trip midpoint and smoothed by a clock that slews small errors instead of
  jumping.
- **Lyrics:** [LRCLIB](https://lrclib.net), a free and open lyrics database. Word-level timing when
  LRCLIB has it (it searches for a word-timed copy of the song); otherwise word timings are estimated
  from line timings by syllables and pauses. Lyrics are fetched on demand and cached locally; nothing is
  bundled. For tracks with only unsynced lyrics (or none), the on-device generator uses a 10-second
  forced-finalization cadence cut at the quietest point, 125 Hz vocal conditioning, onset snapping,
  contextual vocabulary hints, and the reference's language when the recognizer supports it. Reference
  lines are aligned with a text + fuzzy spelling + sound-key edit-distance pass, timed from matched
  words and interpolated at the local singing pace; generated files keep those line breaks. A saved
  take needs start/end coverage and at least 88% of the track, so short dropouts or split takes merge
  instead of discarding everything after the interruption.
- **Exact timing (audio sync):** lyric databases are timed by hand and are often a few hundred
  milliseconds off (two copies of the same song can disagree by half a second). While a song plays,
  LyricScreen listens to the player's own sound through a private Core Audio process tap (on this Mac
  only; nothing is recorded or sent), finds where sung words start (harmonic/percussive separation,
  then a vibrato-robust onset curve in semitone bands), and slides each sung line's word timings over
  it. Once three lines agree on the song's offset it eases the correction into the clock (never a jump,
  never backwards); each line's and word's own offset is remembered, so the next play is exact from the
  first word. The output device's latency (AirPods ~200 ms) is compensated too. macOS asks once for
  "System Audio Recording" permission; the timing card (player dots) shows what it measured, has an
  on/off switch and a 0.05 s manual nudge. `tools/synctest.sh` checks it on synthetic songs.
- **Lock screen:** macOS has no public way to draw over the lock screen. LyricScreen uses a private
  window-server space above the lock screen, as several open-source apps do. Its windows are
  click-through, never take keyboard focus, and stay in the band between the clock and the password
  field. Because it's private API, a future macOS update could break it.
- **Colors:** cover art is analysed in wide-gamut Display P3 OKLab and shaped with BeatBorder's
  True Match, Vibrant or True Whites & Blacks rules, so the lyrics and the BeatBorder rim show the
  same album colors. True Match and Vibrant keep those hues but lift dark colors just enough for
  readable lyrics; True Whites & Blacks snaps near-white and near-black regions to exact white and
  black. True Match also uses accent colors on mostly white covers like BeatBorder's white-cover
  accent option. The window
  previews use the same palette and backdrop as live lyrics, 1:1.
- **Styles:** each style lays a song out once, off the main thread, then draws any moment as a pure
  function of song time. Frames are paced by the display and the app sleeps between words when nothing
  moves.

## Build

Needs the Xcode Command Line Tools only.

```sh
./build.sh                                  # build/LyricScreen.app
./package.sh                                # universal (Apple silicon + Intel) dist/LyricScreen.zip
tools/render.sh visual /tmp/frames 5 9      # render frames of a style to PNGs
tools/record4k.sh wall /tmp/wall.png        # 4K 38-style wall image
tools/record4k.sh reel /tmp/reel.mp4 all    # 4K 38-style reel (use showpieces for the nine Showpieces)
tools/smooth.sh visual                      # smoothness probe: pops, held frames, sleeps, cost
tools/clocksim.sh                           # song-clock simulator: jitter, seeks, pauses
tools/gentest.sh                            # auto-lyrics alignment, timing, coverage and store checks
tools/fxtest.sh                             # new Visualizers: line hand-off and Liquid Glass lens timing
tools/palettetest.sh                        # True Match / Vibrant / True Whites & Blacks palette checks
tools/timingtest.sh                         # clock slew, seek, pause and onset timing checks
```

`build.sh` uses the macOS 26.5 SDK: in the 27 SDK, SwiftUI's `@State` is a macro whose plugin ships
only with Xcode.
