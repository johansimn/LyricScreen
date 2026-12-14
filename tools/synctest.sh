#!/bin/zsh
# Audio-sync harness: tools/synctest.sh [lyrics.json] [trueLag] [vocalLevel] [seed]   (NOBUILD=1 to reuse)
set -euo pipefail
cd "${0:A:h}/.."
BIN=build/synctest
if [[ -z "${NOBUILD:-}" ]]; then
  swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
    -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
    $(find Sources -name '*.swift' -not -path 'Sources/App/*' | sort) tools/synctest/main.swift -o "$BIN"
fi
"$BIN" "$@"
