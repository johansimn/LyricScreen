#!/bin/zsh
# LRCLIBClient matcher edge cases against a mocked LRCLIB (no network): tools/matchertest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Core/LRCLIB.swift Sources/Core/Lyrics.swift Sources/Core/LyricLanguage.swift \
  tools/matchertest/main.swift -o build/matchertest
build/matchertest
