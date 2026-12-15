#!/bin/zsh
# Offline timing tests for the real-time volatile lyric decoder (no Speech framework): tools/livetest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Core/Lyrics.swift Sources/Generate/GenTiming.swift Sources/Generate/LiveDecoder.swift \
  Sources/Generate/LiveCaptions.swift tools/livetest/Support.swift tools/livetest/main.swift -o build/livetest
build/livetest
