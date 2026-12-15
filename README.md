# Lockline

Lyrics of whatever you play in **Spotify** or **Apple Music**, over your Mac's lock screen, each word
lighting up as it's sung, in 26 styles across 4 families.

![Lockline word-by-word lyrics on the macOS lock screen in Visual style](docs/media/lockline-hero.png)

## Video Demos (turn sound on)

**Full Walkthrough — Lock Screen, Full Screen (`⌃⌘F`), 3D Osaka Map, Visualizers & Audio Sync** ([full 1080p MP4](../../releases/download/v1.1.22/Lockline-Full-Showcase.mp4))

https://github.com/user-attachments/assets/2b300ad1-0314-4023-ae4d-130f73545a9d

![Lockline animated lock screen and full-screen lyrics demo](docs/media/lockline-hero-demo.gif)

**All 26 Styles Live in Motion** ([full 1080p MP4](../../releases/download/v1.1.22/Lockline-26-Styles-Wall.mp4))

https://github.com/user-attachments/assets/37fade71-5829-4c64-8d81-0c379e765eb9

![Lockline animated reel across Kinetic Type, Motion Scenes, Phone Screens, and Visualizers](docs/media/lockline-styles-reel.gif)

## Download

Grab **Lockline.zip** from the [latest release](../../releases/latest).

You need **macOS 26 (Tahoe) or newer** and **Spotify** or **Apple Music**.

1. Unzip it and drag **Lockline.app** into Applications.
2. Open it. macOS will say it can't check it for malware, because it isn't from the App Store or a
   paid Apple developer account. Click Done, open **System Settings → Privacy & Security**, scroll
   down and click **Open Anyway** next to Lockline. You only do this once.

## Using it

- Open Lockline. The first time, it walks you through connecting your player (macOS asks once per
  player for permission to read what's playing).
- Pick a style in the window, start a song, and lock your Mac (Control-Command-Q).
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
  LRCLIB lyrics, Lockline can transcribe audio locally on your Mac with zero external uploads.

![Lockline studio window, Audio Sync status popover, and Live Lyrics settings](docs/media/lockline-window-and-sync.png)

## The 26 styles

| Family | Styles |
|---|---|
| Kinetic type (4) | Ship, Fisheye, Visual, Fisheye Visual |
| Motion scenes (7) | Codestyle, Codestyle Visual, Branches, Web, Constellation, Typeset, Typeset Inverted |
| Phone screens (5) | Messages, Money, Map, Japan 3D (Metal Osaka relief), Notifications |
| Visualizers (10) | Aurora, Ink, Neon, Dot Matrix, Vinyl, Stardust, Prism, Rain, Orbit, Scope |

![Lockline Kinetic Type, Motion Scenes, and Phone Screens style gallery](docs/media/lockline-styles-kinetic-motion-phone.png)

![Lockline Visualizers gallery: Aurora, Ink, Neon, Dot Matrix, Vinyl, Stardust, Prism, Rain, Orbit, and Scope](docs/media/lockline-styles-visualizers.png)

The window previews every style with sample text, so you can browse with no
music playing. Size, font, colors (or "match the album cover") and lock-screen options are in the
panels along the top. The player dots show a checklist of what Lockline sees, a per-song timing nudge,
"Look again" for lyrics and "Ask for permission again".

## How it works

![Lockline architecture and audio-synced timing pipeline](docs/media/lockline-how-it-works.png)

- **Song and position:** Apple Events to Spotify / Music, addressed by process so a check never launches
  them, stamped at the round-trip midpoint and smoothed by a clock that slews small errors instead of
  jumping.
- **Lyrics:** [LRCLIB](https://lrclib.net), a free and open lyrics database. Word-level timing when
  LRCLIB has it (it searches for a word-timed copy of the song); otherwise word timings are estimated
  from line timings by syllables and pauses. Lyrics are fetched on demand and cached locally; nothing is
  bundled.
- **Exact timing (audio sync):** lyric databases are timed by hand and are often a few hundred
  milliseconds off (two copies of the same song can disagree by half a second). While a song plays,
  Lockline listens to the player's own sound through a private Core Audio process tap (on this Mac
  only; nothing is recorded or sent), finds where sung words start (harmonic/percussive separation,
  then a vibrato-robust onset curve in semitone bands), and slides each sung line's word timings over
  it. Once three lines agree on the song's offset it eases the correction into the clock (never a jump,
  never backwards); each line's and word's own offset is remembered, so the next play is exact from the
  first word. The output device's latency (AirPods ~200 ms) is compensated too. macOS asks once for
  "System Audio Recording" permission; the timing card (player dots) shows what it measured, has an
  on/off switch and a 0.05 s manual nudge. `tools/synctest.sh` checks it on synthetic songs.
- **Lock screen:** macOS has no public way to draw over the lock screen. Lockline uses a private
  window-server space above the lock screen, as several open-source apps do. Its windows are
  click-through, never take keyboard focus, and stay in the band between the clock and the password
  field. Because it's private API, a future macOS update could break it.
- **Styles:** each style lays a song out once, off the main thread, then draws any moment as a pure
  function of song time. Frames are paced by the display and the app sleeps between words when nothing
  moves.

## Build

Needs the Xcode Command Line Tools only.

```sh
./build.sh                                  # build/Lockline.app
./package.sh                                # universal (Apple silicon + Intel) dist/Lockline.zip
tools/render.sh visual /tmp/frames 5 9      # render frames of a style to PNGs
tools/smooth.sh visual                      # smoothness probe: pops, held frames, sleeps, cost
tools/clocksim.sh                           # song-clock simulator: jitter, seeks, pauses
```

`build.sh` uses the macOS 26.5 SDK: in the 27 SDK, SwiftUI's `@State` is a macro whose plugin ships
only with Xcode.
