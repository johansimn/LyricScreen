# LyricScreen

Word-by-word lyrics for Spotify and Apple Music on your Mac. Show them on your lock screen or let a style take over the whole display. There are 40 styles and each word lights up as it's sung.

I made LyricScreen because I wanted lyrics that feel like part of the song. It sits in your menu bar and stays out of the way until you hit play.

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111111?style=flat-square)](#download) [![40 styles](https://img.shields.io/badge/styles-40-7c3aed?style=flat-square)](#the-40-styles) [![4K 60 fps](https://img.shields.io/badge/4K-60%20fps-0284c7?style=flat-square)](#4k-clips) [![Android app](https://img.shields.io/badge/Android-app-16a34a?style=flat-square)](#android-and-desktop)

[![LyricScreen 40 styles wall in 4K](docs/media/4k/lyricscreen-40-styles-wall-4k.jpg)](../../releases/download/v1.1.25/LyricScreen-40-Styles-4K.mp4)

Jump to: [4K clips](#4k-clips) · [4K stills](#4k-stills) · [Download](#download) · [Android and desktop](#android-and-desktop) · [Using it](#using-it) · [Styles](#the-40-styles) · [How it works](#how-it-works) · [Build](#build) · [Limits](#limits)

## 4K clips

The clips and stills show v1.1.25. Version 1.1.26 replaced Kintsugi with Cereal. The Mac app in v1.1.27 restores the real star patterns in Constellation and updates Slime, Mosaic, Cereal and Cables. Saved Kintsugi selections and pins carry over to Cereal.

I rendered both clips from the real style engine at 3840 × 2160 and 60 fps. They're silent and made from the v1.1.25 styles.

### All 40 styles — 4K 60 fps (60 s)

Every style full screen with its name and a short note.

[![LyricScreen 40 styles wall in 4K](docs/media/4k/lyricscreen-40-styles-wall-4k.jpg)](../../releases/download/v1.1.25/LyricScreen-40-Styles-4K.mp4)

[Download the 4K 60 fps MP4](../../releases/download/v1.1.25/LyricScreen-40-Styles-4K.mp4)

### 11 Showpieces — 4K 60 fps (37 s)

All eleven Showpieces one after another.

[![LyricScreen Showpieces in 4K](docs/media/4k/lyricscreen-family-showpieces-4k.jpg)](../../releases/download/v1.1.25/LyricScreen-Showpieces-4K.mp4)

[Download the 4K 60 fps MP4](../../releases/download/v1.1.25/LyricScreen-Showpieces-4K.mp4)

## 4K stills

I rendered these from the real style engine at 3840 × 2160. They're silent. Click any still to open the lossless PNG pack. Every still here is 3840 × 2160. The older v1.1.24 clips are still on the [v1.1.24 release](../../releases/tag/v1.1.24).

<table>
<tr>
<th width="50%">DJ Booth</th>
<th width="50%">Darts</th>
</tr>
<tr>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-dj-booth-4k.jpg" alt="DJ Booth in 4K" width="380" height="214"></a></td>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-darts-4k.jpg" alt="Darts in 4K" width="380" height="214"></a></td>
</tr>
<tr>
<td width="50%"><strong>Slime</strong></td>
<td width="50%"><strong>Cereal</strong></td>
</tr>
<tr>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-slime-4k.jpg" alt="Slime in 4K" width="380" height="214"></a></td>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-cereal-4k.jpg" alt="Cereal in 4K" width="380" height="214"></a></td>
</tr>
<tr>
<td width="50%"><strong>Stained Glass</strong></td>
<td width="50%"><strong>Flame</strong></td>
</tr>
<tr>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-stained-glass-4k.jpg" alt="Stained Glass in 4K" width="380" height="214"></a></td>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-flame-4k.jpg" alt="Flame in 4K" width="380" height="214"></a></td>
</tr>
<tr>
<td width="50%"><strong>Mosaic</strong></td>
<td width="50%"><strong>Constellation</strong></td>
</tr>
<tr>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-mosaic-4k.jpg" alt="Mosaic in 4K" width="380" height="214"></a></td>
<td align="center" width="50%"><a href="../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip"><img src="docs/media/4k/lyricscreen-constellation-4k.jpg" alt="Constellation in 4K" width="380" height="214"></a></td>
</tr>
</table>

[Download the lossless PNG pack](../../releases/download/v1.1.25/LyricScreen-4K-Screenshots.zip)

## Download

Get **LyricScreen.zip** from the [latest release](../../releases/latest). It's for macOS 26 (Tahoe) or newer. You'll need Spotify or Apple Music too.

1. Unzip it and drag **LyricScreen.app** into Applications.
2. Open it. macOS will say it can't check the app for malware because I don't pay for an Apple developer account. Click Done. Then go to **System Settings → Privacy & Security** and click **Open Anyway** next to LyricScreen. You only do that once.

## Android and desktop

I also made a Flutter version in [`mobile/`](mobile/README.md) for Windows, iOS, Linux and Android. It has the same 40 styles in the same order. It follows the song your player reports, the way the Mac app follows Spotify and Apple Music: lyrics load from LRCLIB, the words light up in time, the colours come from the album cover, and play/pause, skip and seek go back to the player. It has Full Screen Lyrics too (F11 or the full-screen button; Esc leaves, ← → change style, Space plays or pauses). The Mac app is still the only one with the lock screen overlay and the audio tap.

Every build is on the [latest release](../../releases/latest):

- **Windows:** **LyricScreen-Windows.zip**. Unzip it anywhere and run `LyricScreen.exe`. It follows anything in the Windows media controls: Spotify, Apple Music, Media Player, browsers.
- **iOS:** **LyricScreen-iOS-unsigned.ipa**. It isn't signed, so you sign it with your own Apple ID (AltStore, Sideloadly or Xcode) to install it. iOS only shares the Music app's player.
- **Linux:** **LyricScreen-Linux.tar.gz**. Unpack it and run `./lyricscreen`. It follows any MPRIS player (Spotify, Rhythmbox, browsers).
- **Android:** **LyricScreen-Android.apk**. Android asks you once to allow notification access, which is how it shares what's playing in Spotify, YouTube Music and the rest.

GitHub Actions builds all four on every push, and a version tag publishes them. You can build them yourself with `flutter build windows`, `flutter build ios --no-codesign`, `flutter build linux` or `flutter build apk` in `mobile/`.

See [`mobile/README.md`](mobile/README.md) for the rest.

## Using it

![LyricScreen word-by-word lyrics on the macOS lock screen in Visual style in 4K](docs/media/4k/lyricscreen-lockscreen-4k.jpg)

- Open LyricScreen and connect Spotify or Apple Music. macOS asks once for permission to read what's playing.
- Pick a style in the window. Then start a song and hit **Full Screen (⌃⌘F)** or lock your Mac (⌃⌘Q).
- The menu bar icon has the switches I use most (open the window / pinned styles / lyrics on or off / keep the screen awake / show lyrics while unlocked / use the whole lock screen / text size / displays).
- **Full Screen Lyrics:** hit the ⤢ button under the style or **Control-Command-F** in the window. The style takes over the display in its own Space and scales to fit. Move the mouse for the controls. Use ← and → to change style. Space plays or pauses. Esc leaves. When nothing's playing it waits for Spotify or Apple Music.
- **Use the whole screen:** turn this on in the Lock Screen panel if you want lyrics edge to edge instead of the strip between the clock and the password box.
- **Missing or unsynced lyrics:** when LRCLIB has no timed lyrics LyricScreen can listen locally on your Mac and line the words up for you. Nothing gets uploaded. With plain lyrics and a known track length effects start with estimated timing. Local alignment can refine those cues for replay. Live transcription without a reference also uses the selected style.

## The 40 styles

Every style previews with sample text while nothing's playing. That's how I pick one before a song starts.

| Family | Styles |
| --- | --- |
| Kinetic Type | Ship · Fisheye · Visual · Fisheye Visual |
| Motion Scenes | Codestyle · Codestyle Visual · Branches · Web · Constellation · Typeset · Typeset Inverted |
| Phone Screens | Messages · Money · Map · Japan 3D (Metal Osaka relief) · Notifications |
| Visualizers | Aurora · Ink · Neon · Departures · Vinyl · Stardust · Prism · Rain · Orbit · Scope · Liquid Glass · Halo · Spatial |
| Showpieces | Construction · Cables · Hyperspace · Flame · Origami · Mosaic · DJ Booth · Darts · Slime · Cereal · Stained Glass |

Liquid Glass is a glass capsule that settles on each word. Halo wraps ribbons around the word being sung. Spatial lifts glass word tiles into focus. The Showpieces are full scenes like DJ Booth and Darts and Slime. Cables layers heavy studio cables that physically part open to form each glowing word. Slime forms each word from a pool at the center of the screen. The letters melt back into it as the line ends. Mosaic builds each word from glass tiles that fold back toward the center. Cereal letters rise through the milk and sink beneath the surface, leaving ripples. Stained Glass flies jewel-glass shards into leaded words, lights them as they are sung and shatters each line on its way out. Constellation connects stars as each word appears at the end of a line. Departures uses a split-flap board with flights to SNA LAX NRT and COK. I'd show someone those first.

Match the album cover in the window and the previews use the same colors and backdrop as live playback. You can change the size and the font and the colors along the top. Under **Color match** you'll find True Match and Vibrant and True Whites & Blacks and Manual (your own two colors) (the same palette rules as BeatBorder). The player dots show what LyricScreen sees. That's also where you'll find the timing nudge and **Look again** for lyrics and **Ask for permission again**.

The **Performance** panel has frame rate presets from 30 fps to 480 fps or Infinite and resolution presets from 360p to 8K. **Check for Updates…** in the menu bar pulls new versions from GitHub.

![Kinetic Type Motion Scenes and Phone Screens styles in 4K](docs/media/4k/lyricscreen-family-kinetic-motion-phone-4k.jpg)

![Visualizer styles in 4K](docs/media/4k/lyricscreen-family-visualizers-4k.jpg)

![Showpieces styles in 4K](docs/media/4k/lyricscreen-family-showpieces-4k.jpg)

## How it works

![LyricScreen architecture and audio-synced timing pipeline in 4K](docs/media/4k/lyricscreen-how-it-works-4k.png)

I'll keep this short.

- LyricScreen asks Spotify or Apple Music what's playing and how far into the song you are.
- Lyrics come from [LRCLIB](https://lrclib.net) (a free lyrics database). I use word timing when it's there. When it isn't I estimate it from the line timing or line the words up locally on your Mac.
- Audio sync listens to your Mac's own sound through a private Core Audio tap. It stays on your Mac. Nothing is recorded and nothing is sent anywhere.
- Lock screen lyrics sit in a private window space above the lock screen. They're click-through and never take focus. It's a private API so a future macOS update could break it.
- Colors come from the album art with the same palette rules as BeatBorder (True Match / Vibrant / True Whites & Blacks).

## Build

For the Mac app I only need the Xcode Command Line Tools.

```sh
./build.sh                                  # build/LyricScreen.app
./package.sh                                # universal (Apple silicon + Intel) dist/LyricScreen.zip
tools/render.sh visual /tmp/frames 5 9      # render style frames to PNGs
tools/record4k.sh images /tmp/lyric-4k      # 4K wall + posters + stills + diagrams
tools/record4k.sh wallvideo /tmp/wall.mp4 18 14 60          # 4K 60 fps wall clip
tools/record4k.sh reel /tmp/reel.mp4 showpieces 3.0 14 60   # 4K 60 fps Showpieces clip
tools/record4k.sh reel /tmp/reel.mp4 all 1.4 11 60          # 4K 60 fps 40-style clip
tools/smooth.sh visual                      # smoothness probe
tools/clocksim.sh                           # song clock simulator
tools/gentest.sh                            # lyric alignment and timing checks
tools/fxtest.sh                             # visualizer checks
tools/palettetest.sh                        # palette checks
tools/timingtest.sh                         # timing checks
```

`build.sh` uses the macOS 26.5 SDK. The 27 SDK ships SwiftUI's `@State` as a macro that needs full Xcode so I pin the SDK here.

## Limits

I'd rather be upfront about this stuff.

- The Mac app needs macOS 26 (Tahoe) or newer. It only works with Spotify and Apple Music right now.
- Lock screen lyrics use a private system space. They work today and a future macOS update could break them.
- Audio sync needs System Audio Recording permission and only works on the Mac. Nothing leaves your Mac.
- Windows, Linux and Android don't let apps draw on the lock screen, so the Flutter app has Full Screen Lyrics and a Keep the window on top setting instead. It can't line lyrics up by listening to the audio, and it can't write lyrics for songs LRCLIB doesn't have.
- iOS can't draw over other apps or capture audio, and it only shares the Music app's player.
- Apple's fonts can't ship with the app, so Windows, Linux and Android use the closest font they have.
- GitHub Actions builds Windows, Linux, iOS and Android. I haven't run them on a real Windows or Linux machine yet so tell me if something feels off.
