#!/bin/zsh
# LyricsProvider cache-policy test against a mocked LRCLIB (no network): tools/providertest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Core/LyricsProvider.swift Sources/Core/LRCLIB.swift Sources/Core/Lyrics.swift Sources/Core/LyricLanguage.swift \
  Sources/Core/WordTiming.swift Sources/Core/PersonalLyrics.swift \
  tools/providertest/main.swift -o build/providertest
build/providertest
