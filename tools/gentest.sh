#!/bin/zsh
# Offline checks for the auto-lyrics pipeline (no audio, no Speech model): tools/gentest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Core/Lyrics.swift Sources/Core/WordTiming.swift Sources/Core/LyricLanguage.swift Sources/Core/LRCLIB.swift Sources/Core/PersonalLyrics.swift \
  Sources/Generate/GenTiming.swift Sources/Generate/GenReference.swift Sources/Generate/GenStore.swift \
  tools/gentest/main.swift -o build/gentest
build/gentest
