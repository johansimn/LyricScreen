# LyricScreen

Word-by-word lyrics for Spotify and Apple Music on your Mac. Show them on your lock screen or let a style take over the whole display. There are 38 styles and each word lights up as it's sung.

I made LyricScreen because I wanted lyrics that feel like part of the song. It sits in your menu bar and stays out of the way until you hit play.

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111111?style=flat-square)](#download) [![38 styles](https://img.shields.io/badge/styles-38-7c3aed?style=flat-square)](#the-38-styles) [![4K clips](https://img.shields.io/badge/4K-clips-0284c7?style=flat-square)](#watch-the-4k-clips) [![Android app](https://img.shields.io/badge/Android-app-16a34a?style=flat-square)](#android-and-desktop)

[![LyricScreen 38 styles wall in 4K](docs/media/4k/lyricscreen-38-styles-wall-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-38-Styles-Wall-4K.mp4)

Jump to: [4K clips](#watch-the-4k-clips) · [Download](#download) · [Android and desktop](#android-and-desktop) · [Using it](#using-it) · [Styles](#the-38-styles) · [How it works](#how-it-works) · [Build](#build) · [Limits](#limits)

## Watch the 4K clips

I rendered these from the real style engine at 3840 × 2160 and 30 fps. They're silent. Click the wall image or pick a clip below.

- **[38 Styles Wall — 4K (18 s)](../../releases/download/v1.1.23/LyricScreen-38-Styles-Wall-4K.mp4).** Every style moving together.
- **[Showpieces — 4K (31 s)](../../releases/download/v1.1.23/LyricScreen-Showpieces-4K.mp4).** All nine Showpieces one after another.
- **[All 38 Styles — 4K (88 s)](../../releases/download/v1.1.23/LyricScreen-38-Styles-4K.mp4).** Every style full screen with its name and a short note.

### 4K stills

Click any still to open the lossless PNG pack. All seven are 3840 × 2160.

| DJ Booth | Darts |
| --- | --- |
| [![DJ Booth in 4K](docs/media/4k/lyricscreen-dj-booth-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip) | [![Darts in 4K](docs/media/4k/lyricscreen-darts-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip) |
| **Cooking** | **Flame** |
| [![Cooking in 4K](docs/media/4k/lyricscreen-cooking-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip) | [![Flame in 4K](docs/media/4k/lyricscreen-flame-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip) |
| **Mosaic** | **Constellation** |
| [![Mosaic in 4K](docs/media/4k/lyricscreen-mosaic-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip) | [![Constellation in 4K](docs/media/4k/lyricscreen-constellation-4k.jpg)](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip) |

[Download the lossless PNG pack](../../releases/download/v1.1.23/LyricScreen-4K-Screenshots.zip)

<details>
<summary>Older 1080p walkthroughs with sound</summary>

These are from an earlier release. They have sound.

**Full walkthrough (lock screen / full screen / 3D Osaka map / audio sync)** ([1080p MP4](../../releases/download/v1.1.22/LyricScreen-Full-Showcase.mp4))

https://github.com/user-attachments/assets/f817f86f-06c5-4e59-8186-5f5e28077c4e

![LyricScreen animated lock screen and full-screen lyrics demo](docs/media/lyricscreen-hero-demo.gif)

**26-style reel — 1080p** ([1080p MP4](../../releases/download/v1.1.22/LyricScreen-26-Styles-Wall.mp4))

https://github.com/user-attachments/assets/b9eb4538-83ff-495d-95ec-ec37a76e8618

![LyricScreen animated style reel](docs/media/lyricscreen-styles-reel.gif)

</details>

## Download

Get **LyricScreen.zip** from the [latest release](../../releases/latest). It's for macOS 26 (Tahoe) or newer. You'll need Spotify or Apple Music too.

1. Unzip it and drag **LyricScreen.app** into Applications.
2. Open it. macOS will say it can't check the app for malware because I don't pay for an Apple developer account. Click Done. Then go to **System Settings → Privacy & Security** and click **Open Anyway** next to LyricScreen. You only do that once.

## Android and desktop

I also made a Flutter companion app in [`mobile/`](mobile/README.md). It has the same 38 styles in the same order. You can look up lyrics from LRCLIB and play a word-by-word demo without a Mac. It's a standalone player though. The Mac app is still the one with the lock screen overlay and the audio tap.

- **Android:** grab the [v1.1.23 APK](../../releases/download/v1.1.23/LyricScreen-Android.apk). You can also build it with `cd mobile && flutter build apk --release`.
- **Windows and Linux:** GitHub Actions builds both on every push. You can grab the build artifacts from the [Actions page](../../actions/workflows/build.yml) or build them yourself with `flutter build windows --release` and `flutter build linux --release`.
- **iOS:** the project is in `mobile/ios`. I haven't built it here because my Mac doesn't have full Xcode. On a Mac with Xcode run `cd mobile && flutter build ios --no-codesign`.

See [`mobile/README.md`](mobile/README.md) for the rest.

## Using it

![LyricScreen word-by-word lyrics on the macOS lock screen in Visual style](docs/media/lyricscreen-hero.png)

- Open LyricScreen and connect Spotify or Apple Music. macOS asks once for permission to read what's playing.
- Pick a style in the window. Then start a song and hit **Full Screen (⌃⌘F)** or lock your Mac (⌃⌘Q).
- The menu bar icon has the switches I use most (open the window / pinned styles / lyrics on or off / keep the screen awake / show lyrics while unlocked / use the whole lock screen / text size / displays).
- **Full Screen Lyrics:** hit the ⤢ button under the style or **Control-Command-F** in the window. The style takes over the display in its own Space and scales to fit. Move the mouse for the controls. Use ← and → to change style. Space plays or pauses. Esc leaves. When nothing's playing it waits for Spotify or Apple Music.
- **Use the whole screen:** turn this on in the Lock Screen panel if you want lyrics edge to edge instead of the strip between the clock and the password box.
- **Missing or unsynced lyrics:** when LRCLIB has no timed lyrics LyricScreen can listen locally on your Mac and line the words up for you. Nothing gets uploaded. If LRCLIB has plain words it keeps those exact words and uses the audio only to time them.

![LyricScreen studio window and sync settings](docs/media/lyricscreen-window-and-sync.png)

## The 38 styles

Every style previews with sample text while nothing's playing. That's how I pick one before a song starts.

| Family | Styles |
| --- | --- |
| Kinetic Type | Ship · Fisheye · Visual · Fisheye Visual |
| Motion Scenes | Codestyle · Codestyle Visual · Branches · Web · Constellation · Typeset · Typeset Inverted |
| Phone Screens | Messages · Money · Map · Japan 3D (Metal Osaka relief) · Notifications |
| Visualizers | Aurora · Ink · Neon · Dot Matrix · Vinyl · Stardust · Prism · Rain · Orbit · Scope · Liquid Glass · Halo · Spatial |
| Showpieces | Construction · Snakes · Hyperspace · Flame · Origami · Mosaic · DJ Booth · Darts · Cooking |

Liquid Glass is a glass capsule that settles on each word. Halo wraps ribbons around the word being sung. Spatial lifts glass word tiles into focus. The Showpieces are full scenes like DJ Booth and Darts and Cooking. I'd show someone those first.

Match the album cover in the window and the previews use the same colors and backdrop as live playback. You can change the size and the font and the colors along the top. Under **Color match** you'll find True Match and Vibrant and True Whites & Blacks (the same palette rules as BeatBorder). The player dots show what LyricScreen sees. That's also where you'll find the timing nudge and **Look again** for lyrics and **Ask for permission again**.

![LyricScreen style gallery](docs/media/lyricscreen-styles-kinetic-motion-phone.png)

![LyricScreen visualizers gallery](docs/media/lyricscreen-styles-visualizers.png)

## How it works

![LyricScreen architecture and audio-synced timing pipeline](docs/media/lyricscreen-how-it-works.png)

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
tools/record4k.sh wall /tmp/wall.png        # 4K 38-style wall image
tools/record4k.sh reel /tmp/reel.mp4 all    # 4K style reel (use showpieces for the Showpieces family)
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
- The Android and desktop app is a standalone lyric player and LRCLIB browser. It doesn't draw over other apps and it doesn't sync with media controls in this build.
- iOS can't draw over other apps or capture Spotify and Apple Music audio.
- GitHub Actions builds Windows and Linux now. I haven't run them on a real Windows or Linux machine yet so tell me if something feels off.
- I haven't built the iOS project here because my Mac doesn't have full Xcode.
