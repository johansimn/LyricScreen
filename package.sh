#!/bin/zsh
# Builds a shareable LyricScreen.zip in ./dist: a universal app (Apple silicon + Intel) plus a short
# "how to open" note. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "${0:A:h}"

./build.sh >/dev/null
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
APP=build/LyricScreen.app

# Rebuild the executable for Intel too and merge the two into one universal binary.
swiftc -O -swift-version 5 -sdk "$SDK" -target x86_64-apple-macos26.0 -module-cache-path build/ModuleCache-x86 \
  -framework AppKit -framework SwiftUI -framework QuartzCore -framework IOKit \
  -framework NaturalLanguage -framework MapKit -framework CoreLocation \
  $(find Sources -name '*.swift' | sort) -o build/LyricScreen-x86_64
lipo -create "$APP/Contents/MacOS/LyricScreen" build/LyricScreen-x86_64 -output build/LyricScreen-universal
mv build/LyricScreen-universal "$APP/Contents/MacOS/LyricScreen"
codesign --force --sign - --identifier local.lyricscreen.app "$APP"

rm -rf dist && mkdir -p dist/LyricScreen
cp -R "$APP" dist/LyricScreen/
cat > "dist/LyricScreen/How to open LyricScreen.txt" <<'NOTE'
LyricScreen: word-synced lyrics for Spotify or Apple Music, in full-screen desktop mode or over
your Mac's lock screen, lighting each word as it's sung.

Needs: macOS 26 (Tahoe) or newer, and Spotify or Apple Music.

1. Drag LyricScreen.app into your Applications folder.
2. Open it. macOS will say it can't check it for malware, because it isn't from the App Store or a
   paid Apple developer account. Click Done, then open System Settings > Privacy & Security, scroll
   down, and click "Open Anyway" next to LyricScreen. Confirm once more. You only do this once.
3. Follow the welcome steps: allow LyricScreen to read your player, and (for exact timing) System
   Audio Recording. Nothing is recorded or sent anywhere.
4. Pick a style, play a song, and open Full Screen or lock your Mac (Control-Command-Q).
NOTE
ditto -c -k --norsrc --noextattr --keepParent dist/LyricScreen dist/LyricScreen.zip
echo "Created dist/LyricScreen.zip"
