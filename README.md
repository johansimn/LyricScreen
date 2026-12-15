# LyricScreen

Word-by-word lyrics of whatever you play in **Spotify** or **Apple Music** — in **full-screen
desktop mode**, **floating on your desktop**, or **over your Mac's lock screen** — each word
lighting up as it's sung, in 29 styles across 4 families.

![LyricScreen word-by-word lyrics on the macOS lock screen in Visual style](docs/media/lyricscreen-hero.png)

## Video Demos (turn sound on)

**Full Walkthrough — Lock Screen, Full Screen (`⌃⌘F`), 3D Osaka Map, Visualizers & Audio Sync** ([full 1080p MP4](../../releases/download/v1.1.22/LyricScreen-Full-Showcase.mp4))

https://github.com/user-attachments/assets/f817f86f-06c5-4e59-8186-5f5e28077c4e

![LyricScreen animated lock screen and full-screen lyrics demo](docs/media/lyricscreen-hero-demo.gif)

**All 26 Styles Live in Motion** ([full 1080p MP4](../../releases/download/v1.1.22/LyricScreen-26-Styles-Wall.mp4))

https://github.com/user-attachments/assets/b9eb4538-83ff-495d-95ec-ec37a76e8618

![LyricScreen animated reel across Kinetic Type, Motion Scenes, Phone Screens, and Visualizers](docs/media/lyricscreen-styles-reel.gif)

## Download

Grab **LyricScreen.zip** from the [latest release](../../releases/latest).

You need **macOS 26 (Tahoe) or newer** and **Spotify** or **Apple Music**.

1. Unzip it and drag **LyricScreen.app** into Applications.
2. Open it. macOS will say it can't check it for malware, because it isn't from the App Store or a
   paid Apple developer account. Click Done, open **System Settings → Privacy & Security**, scroll
   down and click **Open Anyway** next to LyricScreen. You only do this once.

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
  LRCLIB lyrics, LyricScreen can transcribe audio locally on your Mac with zero external uploads.

![LyricScreen studio window, Audio Sync status popover, and Live Lyrics settings](docs/media/lyricscreen-window-and-sync.png)

## The 29 styles

| Family | Styles |
|---|---|
| Kinetic type (4) | Ship, Fisheye, Visual, Fisheye Visual |
| Motion scenes (7) | Codestyle, Codestyle Visual, Branches, Web, Constellation, Typeset, Typeset Inverted |
| Phone screens (5) | Messages, Money, Map, Japan 3D (Metal Osaka relief), Notifications |
| Visualizers (13) | Aurora, Ink, Neon, Dot Matrix, Vinyl, Stardust, Prism, Rain, Orbit, Scope, Liquid Glass, Halo, Spatial |

![LyricScreen Kinetic Type, Motion Scenes, and Phone Screens style gallery](docs/media/lyricscreen-styles-kinetic-motion-phone.png)

![LyricScreen Visualizers gallery: Aurora, Ink, Neon, Dot Matrix, Vinyl, Stardust, Prism, Rain, Orbit, and Scope](docs/media/lyricscreen-styles-visualizers.png)

The newest Visualizers are **Liquid Glass**, a magnifying capsule of glass that rides the line and
settles on each word as it lights; **Halo**, living multi-colour ribbons that circle each sung word;
and **Spatial**, floating glass word tiles where the sung word lifts into focus like an Apple TV row.

The window previews every style with sample text, so you can browse with no
music playing. Size, font, colors (or "match the album cover") and lock-screen options are in the
panels along the top. The player dots show a checklist of what LyricScreen sees, a per-song timing nudge,
"Look again" for lyrics and "Ask for permission again".

## How it works

![LyricScreen architecture and audio-synced timing pipeline](docs/media/lyricscreen-how-it-works.png)

- **Song and position:** Apple Events to Spotify / Music, addressed by process so a check never launches
  them, stamped at the round-trip midpoint and smoothed by a clock that slews small errors instead of
  jumping.
- **Lyrics:** [LRCLIB](https://lrclib.net), a free and open lyrics database. Word-level timing when
  LRCLIB has it (it searches for a word-timed copy of the song); otherwise word timings are estimated
  from line timings by syllables and pauses. Lyrics are fetched on demand and cached locally; nothing is
  bundled.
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
- **Styles:** each style lays a song out once, off the main thread, then draws any moment as a pure
  function of song time. Frames are paced by the display and the app sleeps between words when nothing
  moves.

## Build

Needs the Xcode Command Line Tools only.

```sh
./build.sh                                  # build/LyricScreen.app
./package.sh                                # universal (Apple silicon + Intel) dist/LyricScreen.zip
tools/render.sh visual /tmp/frames 5 9      # render frames of a style to PNGs
tools/smooth.sh visual                      # smoothness probe: pops, held frames, sleeps, cost
tools/clocksim.sh                           # song-clock simulator: jitter, seeks, pauses
```

`build.sh` uses the macOS 26.5 SDK: in the 27 SDK, SwiftUI's `@State` is a macro whose plugin ships
only with Xcode.
