#!/bin/zsh
# Offline 4K media renderer for LyricScreen:
#   tools/record4k.sh wall /tmp/wall.png
#   tools/record4k.sh stills /tmp/stills
#   tools/record4k.sh posters /tmp/posters
#   tools/record4k.sh images /tmp/lyric-media
#   tools/record4k.sh wallvideo /tmp/wall.mp4 [seconds] [Mbps] [fps]
#   tools/record4k.sh reel /tmp/reel.mp4 all|showpieces [secondsPerStyle] [Mbps] [fps]
set -euo pipefail
cd "${0:A:h}/.."
BIN=${RECORD4K_BIN:-build/record4k}
mkdir -p "${BIN:h}"
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  $(find Sources -name '*.swift' -not -path 'Sources/App/*' | sort) tools/record4k/main.swift -o "$BIN"
# The command-line binary has no app bundle; put the Osaka map data beside it.
cp -f Resources/District-osaka.json "${BIN:h}/District-osaka.json"
"$BIN" "$@"
