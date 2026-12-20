#!/bin/zsh
# Records Full Screen frame by frame at 3840 × 2160 for the README (see tools/capture4k/main.swift):
#   tools/capture4k.sh /tmp/capture [--styles aurora,flame] [--seconds 5] [--verify]
# Builds the app first (capture mode is in the app, off unless LYRICSCREEN_CAPTURE=1). Needs Screen
# Recording permission for the terminal that runs it.
set -euo pipefail
cd "${0:A:h}/.."
./build.sh >/dev/null
BIN=build/capture4k
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path build/ModuleCache -import-objc-header tools/capture4k/VirtualDisplay.h \
  tools/capture4k/main.swift -o "$BIN"
"$BIN" "$@"
