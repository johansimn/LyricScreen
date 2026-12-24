# LyricScreen

Word-by-word lyrics for Spotify and Apple Music on your Mac. Put them on your lock screen or let one of 41 styles take over the whole display. Each word lights up as it's sung.

I made LyricScreen because I wanted lyrics that feel like part of the song. It sits in the menu bar and stays out of the way until you hit play.

[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111111?style=flat-square)](#download) [![41 styles](https://img.shields.io/badge/styles-41-7c3aed?style=flat-square)](#the-41-styles) [![Windows · Linux · iOS · Android](https://img.shields.io/badge/also-Windows%20·%20Linux%20·%20iOS%20·%20Android-2563eb?style=flat-square)](#windows-linux-ios-and-android) [![Latest release](https://img.shields.io/github/v/release/johansimn/LyricScreen?style=flat-square&label=release)](../../releases/latest)

![The LyricScreen window, recorded on a Mac, with the DJ Booth style playing](docs/media/real/lyricscreen-app-dj-booth.jpg)

> **Every picture and clip on this page, apart from [the film](#the-film), is a real screen recording of LyricScreen running on a MacBook Pro.** The styles were recorded from the app's own Full Screen on a 3840 × 2160 display the recorder adds to the Mac while it runs, at 60 fps and one frame at a time: the app puts each frame on the screen and the recorder takes it from there, so no frame is ever dropped or doubled. Nothing in those recordings is rendered separately or mocked up; the clips only add crossfades and a label with each style's name. The words are LyricScreen's own sample lines, which every style plays while you browse.

**[Download for Mac](../../releases/latest)** · [Watch it](#watch-it) · [Windows, Linux, iOS, Android](#windows-linux-ios-and-android) · [Using it](#using-it) · [The 41 styles](#the-41-styles) · [How it works](#how-it-works) · [Build](#build) · [Limits](#limits)

## Watch it

### The film

[![The LyricScreen film: a play button between the Spotify and Apple Music icons, under the words Press play](docs/media/film/lyricscreen-film.jpg)](../../releases/download/v1.1.31/LyricScreen-landscape-4K60.mp4)

▶ **[Watch the film in 4K](../../releases/download/v1.1.31/LyricScreen-landscape-4K60.mp4)** (MP4, 3840 × 2160, 60 fps, 30 s, with sound, 216 MB) · **[Vertical version](../../releases/download/v1.1.31/LyricScreen-vertical-4K60.mp4)** (2160 × 3840, 216 MB)

Nine of the 41 styles in 30 seconds: Visual, Ship, Fisheye, Branches, Constellation, Messages, Aurora, Origami and Fireworks. The app's own code draws the styles. The backgrounds, the MacBook and the transitions were made for the film, so it isn't a screen recording. The music is my own track, *Afterglow Signal*. Sound effects by Keeran Jagadesan (MIT).

### Recorded from the app

Eight of the styles, recorded from the app's Full Screen in 4K and played here at 1080p (15 s, silent):

https://github.com/user-attachments/assets/4d7ec96b-0679-4249-b1b1-1ddc6c936d30

Every family has its own clip further down, in [The 41 styles](#the-41-styles). Here are all 41 at a glance:

[![All 41 LyricScreen styles, each recorded from the app's Full Screen](docs/media/real/lyricscreen-41-styles-wall.jpg)](../../releases/download/v1.1.31/LyricScreen-4K-41-Styles.mp4)

▶ **[All 41 styles in 4K](../../releases/download/v1.1.31/LyricScreen-4K-41-Styles.mp4)** (MP4, 3840 × 2160, 60 fps, 2 min 53 s, 812 MB) · 🖼 **[Every style as a 4K still](../../releases/download/v1.1.31/LyricScreen-4K-Stills.zip)** (ZIP, 55 MB)

## Download

Get **LyricScreen.zip** from the [latest release](../../releases/latest). You need **macOS 26 (Tahoe) or newer** and **Spotify** or **Apple Music**.

1. Unzip it and drag **LyricScreen.app** into Applications.
2. Open it. macOS will say it can't check the app for malware, because I don't pay for an Apple developer account. Click **Done**, then go to **System Settings → Privacy & Security** and click **Open Anyway** next to LyricScreen. You only do this once.
3. Play a song. LyricScreen asks once for permission to read what's playing.

It updates itself: **Check for Updates…** in the menu bar pulls the newest version from GitHub.

## Windows, Linux, iOS and Android

There's also a Flutter version in [`mobile/`](mobile/README.md), with the same 41 styles in the same order. It follows the song your player reports, loads lyrics from LRCLIB, lights the words in time, takes its colours from the album cover, and sends play/pause, skip and seek back to the player. It has Full Screen Lyrics and checks GitHub for updates too.

| Platform | Download | Follows |
| --- | --- | --- |
| **Windows** | **LyricScreen-Windows.zip**. Unzip anywhere, run `LyricScreen.exe`. | Anything in the Windows media controls: Spotify, Apple Music, Media Player, browsers |
| **Linux** | **LyricScreen-Linux.tar.gz**. Unpack, run `./lyricscreen`. | Any MPRIS player: Spotify, Rhythmbox, browsers |
| **Android** | **LyricScreen-Android.apk**. Allow notification access once. | Spotify, YouTube Music and the rest |
| **iOS** | **LyricScreen-iOS-unsigned.ipa**. Sign it with your own Apple ID (AltStore, Sideloadly or Xcode). | The Music app (iOS only shares that one) |

All four are on the [latest release](../../releases/latest). GitHub Actions builds them on every push, and a version tag publishes them. See [`mobile/README.md`](mobile/README.md) for more.

## Using it

<table>
<tr>
<td width="50%"><img src="docs/media/real/lyricscreen-app-constellation.jpg" alt="The LyricScreen window showing the Constellation style" width="100%"></td>
<td width="50%"><img src="docs/media/real/lyricscreen-app-japan-3d.jpg" alt="The LyricScreen window showing the Japan 3D style" width="100%"></td>
</tr>
<tr>
<td><sub>The window: pick a style at the top, or from the grid below. Size, Font, Lock Screen, Colors, Live Lyrics and Performance are along the top.</sub></td>
<td><sub>Every style previews live with sample lines, so you can choose one before a song starts.</sub></td>
</tr>
</table>

- **Pick a style** in the window with the arrows or from the grid, then click **Select**. The pin keeps it in the menu bar's quick list.
- **Full Screen Lyrics:** press the ⤢ button under the style, or **Control-Command-F**. The style takes over the display in its own Space. Move the mouse for the controls, use **←** and **→** to change style, **Space** to play or pause and **Esc** to leave.
- **Lock screen:** lock your Mac (**Control-Command-Q**) while music plays and the lyrics show between the clock and the password box. Turn on **Use the whole screen** in the Lock Screen panel for edge-to-edge lyrics.
- **Menu bar:** open the window, pinned styles, lyrics on or off, keep the screen awake, show lyrics while unlocked, text size and displays.
- **Colours:** under **Colors → Color match** choose True Match, Vibrant, True Whites & Blacks (the same palette rules as BeatBorder) or Manual for your own two colours.
- **Performance:** frame-rate presets from 30 to 480 fps or Infinite, and resolution presets from 360p to 8K.
- **Missing or unsynced lyrics:** when LRCLIB has no timed lyrics, LyricScreen can listen on your Mac and line the words up itself. Nothing is uploaded.

## The 41 styles

Each clip and picture below was recorded from the app's Full Screen at 3840 × 2160 and 60 fps. The clips play each style for about two seconds, at 1080p so GitHub can play them in the page; the [4K clip](../../releases/download/v1.1.31/LyricScreen-4K-41-Styles.mp4) has all 41 at full resolution, each from the start of its line to the end.

### Kinetic Type

Type that moves on its own.

https://github.com/user-attachments/assets/70268098-3e22-40e9-8cbc-663928133810

<table>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/ship.jpg" alt="Ship style, captured from the LyricScreen app" width="100%"><br><strong>Ship</strong><br><sub>Words land one by one on a wall that drifts in 3D.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/fisheye.jpg" alt="Fisheye style, captured from the LyricScreen app" width="100%"><br><strong>Fisheye</strong><br><sub>Three words at a time, swelling through a lens.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/visual.jpg" alt="Visual style, captured from the LyricScreen app" width="100%"><br><strong>Visual</strong><br><sub>A centred stack with an icon beside every word that has one.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/fisheye-visual.jpg" alt="Fisheye Visual style, captured from the LyricScreen app" width="100%"><br><strong>Fisheye Visual</strong><br><sub>Fisheye, with icons.</sub></td>
</tr>
</table>

### Motion Scenes

Small scenes built around the line.

https://github.com/user-attachments/assets/345b4eeb-fae2-4be2-aaa7-3e33f4e1cbe7

<table>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/codestyle.jpg" alt="Codestyle style, captured from the LyricScreen app" width="100%"><br><strong>Codestyle</strong><br><sub>The lyric typed out as code under a blinking cursor.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/codestyle-visual.jpg" alt="Codestyle Visual style, captured from the LyricScreen app" width="100%"><br><strong>Codestyle Visual</strong><br><sub>Codestyle, with icons.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/branches.jpg" alt="Branches style, captured from the LyricScreen app" width="100%"><br><strong>Branches</strong><br><sub>A line grows, and each word lights a node on it.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/web.jpg" alt="Web style, captured from the LyricScreen app" width="100%"><br><strong>Web</strong><br><sub>Each line spun into a web, one strand per word.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/constellation.jpg" alt="Constellation style, captured from the LyricScreen app" width="100%"><br><strong>Constellation</strong><br><sub>Each sung word lights a star at the tip of a growing constellation.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/typeset.jpg" alt="Typeset style, captured from the LyricScreen app" width="100%"><br><strong>Typeset</strong><br><sub>Lyrics build one word at a time in a centered block of type.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/typeset-inverted.jpg" alt="Typeset Inverted style, captured from the LyricScreen app" width="100%"><br><strong>Typeset Inverted</strong><br><sub>Light album-colored type on a dark canvas.</sub></td>
<td width="50%"></td>
</tr>
</table>

### Phone Screens

The song told through a phone's own screens.

https://github.com/user-attachments/assets/4ba16aa6-352a-45b9-ab2b-2cd532836f10

<table>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/messages.jpg" alt="Messages style, captured from the LyricScreen app" width="100%"><br><strong>Messages</strong><br><sub>The song as a message thread, a bubble per line.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/money.jpg" alt="Money style, captured from the LyricScreen app" width="100%"><br><strong>Money</strong><br><sub>The song as a run of payments, one per line.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/map.jpg" alt="Map style, captured from the LyricScreen app" width="100%"><br><strong>Map</strong><br><sub>A night walk through the city, with a pin for every lyric line.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/japan-map.jpg" alt="Japan 3D style, captured from the LyricScreen app" width="100%"><br><strong>Japan 3D</strong><br><sub>Follow the lyric route in a dark, three-dimensional city.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/notifications.jpg" alt="Notifications style, captured from the LyricScreen app" width="100%"><br><strong>Notifications</strong><br><sub>Lines arrive as notifications, stacks and widgets.</sub></td>
<td width="50%"></td>
</tr>
</table>

### Visualizers

Light, glass and motion around each word.

https://github.com/user-attachments/assets/c8a6dd1c-f8d2-424e-a63b-1b3bd361ac3e

https://github.com/user-attachments/assets/beda6d1b-f681-4dbb-8b84-fa48e55a42dd

<table>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/aurora.jpg" alt="Aurora style, captured from the LyricScreen app" width="100%"><br><strong>Aurora</strong><br><sub>Northern lights fold over a mountain lake, brighten above every sung word and surge with each new line.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/ink.jpg" alt="Ink style, captured from the LyricScreen app" width="100%"><br><strong>Ink</strong><br><sub>Each word blooms as a drop of ink that bleeds into the page.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/neon.jpg" alt="Neon style, captured from the LyricScreen app" width="100%"><br><strong>Neon</strong><br><sub>Glass tubes bent into the words, striking on with a flicker as they're sung.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/matrix.jpg" alt="Departures style, captured from the LyricScreen app" width="100%"><br><strong>Departures</strong><br><sub>A split-flap board reveals the lyrics beside flights to SNA, LAX, NRT and COK.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/vinyl.jpg" alt="Vinyl style, captured from the LyricScreen app" width="100%"><br><strong>Vinyl</strong><br><sub>The lyrics ride a record's groove and light as they pass under the needle.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/stardust.jpg" alt="Stardust style, captured from the LyricScreen app" width="100%"><br><strong>Stardust</strong><br><sub>Words condense out of drifting dust and blow away after.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/prism.jpg" alt="Prism style, captured from the LyricScreen app" width="100%"><br><strong>Prism</strong><br><sub>Each word waits split into spectrum and converges into white light when sung.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/rain.jpg" alt="Rain style, captured from the LyricScreen app" width="100%"><br><strong>Rain</strong><br><sub>Lyrics wiped onto a fogged window while the rain runs down.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/orbit.jpg" alt="Orbit style, captured from the LyricScreen app" width="100%"><br><strong>Orbit</strong><br><sub>The words ride a tilted ring that turns each one to the front as it's sung.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/scope.jpg" alt="Scope style, captured from the LyricScreen app" width="100%"><br><strong>Scope</strong><br><sub>An oscilloscope beam sweeps the line and traces every word's waveform.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/liquid-glass.jpg" alt="Liquid Glass style, captured from the LyricScreen app" width="100%"><br><strong>Liquid Glass</strong><br><sub>A liquid-glass lens glides from word to word, magnifying each one as it lights.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/halo.jpg" alt="Halo style, captured from the LyricScreen app" width="100%"><br><strong>Halo</strong><br><sub>Living ribbons of coloured light circle each word as it's sung.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/spatial.jpg" alt="Spatial style, captured from the LyricScreen app" width="100%"><br><strong>Spatial</strong><br><sub>Glass word tiles float on a shelf and the sung word lifts into focus.</sub></td>
<td width="50%"></td>
</tr>
</table>

### Showpieces

Whole scenes. These are the heavy ones.

https://github.com/user-attachments/assets/a5eaf2a1-0644-48d2-98c9-9bdae1c18903

https://github.com/user-attachments/assets/06389251-a890-46dc-9515-5112a1c9b94a

<table>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/construction.jpg" alt="Construction style, captured from the LyricScreen app" width="100%"><br><strong>Construction</strong><br><sub>A neon-lit building site where towers rise and window lights draw each word.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/cables.jpg" alt="Cables style, captured from the LyricScreen app" width="100%"><br><strong>Cables</strong><br><sub>Lyrics moulded in cable rubber sit in a wall of braided cables that part as each word arrives; sung words glow from inside.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/hyperspace.jpg" alt="Hyperspace style, captured from the LyricScreen app" width="100%"><br><strong>Hyperspace</strong><br><sub>Stars stretch into streaks as the ship surges on every word and jumps to hyperspace on each new line.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/flame.jpg" alt="Flame style, captured from the LyricScreen app" width="100%"><br><strong>Flame</strong><br><sub>A real fire burns beneath the words; each sung word glows white-hot and the flames flare up under it.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/origami.jpg" alt="Origami style, captured from the LyricScreen app" width="100%"><br><strong>Origami</strong><br><sub>Folded paper facets unfold into sculptural words.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/mosaic.jpg" alt="Mosaic style, captured from the LyricScreen app" width="100%"><br><strong>Mosaic</strong><br><sub>Words are laid in hand-cut tesserae on a gold mosaic wall; the tiles drop into place, gleam as they're sung and fall loose at the end.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/dj-booth.jpg" alt="DJ Booth style, captured from the LyricScreen app" width="100%"><br><strong>DJ Booth</strong><br><sub>A live DJ booth, club lights and a jumping crowd while the lyrics roll past.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/darts.jpg" alt="Darts style, captured from the LyricScreen app" width="100%"><br><strong>Darts</strong><br><sub>A dart lands on the angled board for each word.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/slime.jpg" alt="Slime style, captured from the LyricScreen app" width="100%"><br><strong>Slime</strong><br><sub>Words condense out of beads of slime, wobble into shape and run back down in drips.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/cereal.jpg" alt="Cereal style, captured from the LyricScreen app" width="100%"><br><strong>Cereal</strong><br><sub>Letters rise through the milk, float as they’re sung and sink beneath the surface.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/media/real/styles/stained-glass.jpg" alt="Stained Glass style, captured from the LyricScreen app" width="100%"><br><strong>Stained Glass</strong><br><sub>Jewel-glass shards fly in and solder into each word, light pours through as it's sung, then the line cracks and shatters.</sub></td>
<td width="50%" valign="top"><img src="docs/media/real/styles/fireworks.jpg" alt="Fireworks style, captured from the LyricScreen app" width="100%"><br><strong>Fireworks</strong><br><sub>Comets climb over a harbour skyline and burst into each word; it burns like lancework as it's sung, then flares and burns out in embers.</sub></td>
</tr>
</table>

## How it works

- LyricScreen asks Spotify or Apple Music what's playing and how far into the song you are.
- Lyrics come from [LRCLIB](https://lrclib.net), a free lyrics database. It uses word timing when LRCLIB has it. Otherwise it estimates word timing from the line timing, or lines the words up by listening on your Mac.
- Audio sync listens to your Mac's own sound through a private Core Audio tap. It stays on your Mac: nothing is recorded and nothing is sent anywhere.
- Lock-screen lyrics sit in a private window space above the lock screen. They're click-through and never take focus. It's a private API, so a future macOS update could break it.
- Colours come from the album art, with the same palette rules as [BeatBorder](https://github.com/johansimn/BeatBorder).

## Build

The Mac app only needs the Xcode Command Line Tools.

```sh
./build.sh                                  # build/LyricScreen.app
./package.sh                                # universal (Apple silicon + Intel) dist/LyricScreen.zip
tools/render.sh visual /tmp/frames 5 9      # render style frames to PNGs
tools/capture4k.sh ~/Captures/raw           # record every style's Full Screen in 4K, frame by frame
tools/readme-media.sh ~/Captures/raw ~/Captures/out   # this README's pictures and clips from that
tools/smooth.sh visual                      # smoothness probe
tools/clocksim.sh                           # song clock simulator
tools/gentest.sh                            # lyric alignment and timing checks
tools/fxtest.sh                             # visualizer checks
tools/palettetest.sh                        # palette checks
tools/timingtest.sh                         # timing checks
```

`build.sh` uses the macOS 26.5 SDK. The 27 SDK ships SwiftUI's `@State` as a macro that needs full Xcode, so the SDK is pinned.

For the other platforms, run `flutter build windows`, `flutter build linux`, `flutter build apk` or `flutter build ios --no-codesign` in `mobile/`.

## Limits

- The Mac app needs macOS 26 (Tahoe) or newer and works with Spotify and Apple Music only.
- Lock-screen lyrics use a private system space. They work today, but a future macOS update could break them.
- Audio sync needs the System Audio Recording permission and only works on the Mac.
- Windows, Linux and Android don't let apps draw on the lock screen, so the Flutter app has Full Screen Lyrics and a Keep the window on top setting instead. It can't line lyrics up by listening, and it can't write lyrics for songs LRCLIB doesn't have.
- iOS can't draw over other apps or capture audio, and it only shares the Music app's player.
- Apple's fonts can't ship with the app, so Windows, Linux and Android use the closest font they have.
- GitHub Actions builds Windows, Linux, iOS and Android, but I haven't run them on a real Windows or Linux machine yet. Tell me if something feels off.
