#!/bin/zsh
# Lyric lookup coverage probe: tools/lyricprobe.sh [filter]   (NOBUILD=1 to reuse, PROBE_OFFLINE=1, PROBE_VERBOSE=1, PROBE_FAIL=/api/search to inject failures)
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
BIN=build/lyricprobe
if [[ -z "${NOBUILD:-}" ]]; then
  swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
    -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
    Sources/Core/LRCLIB.swift Sources/Core/Lyrics.swift Sources/Core/LyricLanguage.swift \
    tools/lyricprobe/main.swift -o "$BIN"
fi
"$BIN" "$@"
