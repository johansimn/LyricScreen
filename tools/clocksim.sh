#!/bin/zsh
# Clock simulator: tools/clocksim.sh [profile|all|bench|demand] [seconds] [seed]
# BASELINE=1 builds against the pre-change clock API (-D BASELINE). NOBUILD=1 reuses the last build.
set -euo pipefail
cd "${0:A:h}/.."
BIN=${CLOCKSIM_BIN:-build/clocksim${BASELINE:+-baseline}}
mkdir -p "${BIN:h}"
if [[ -z "${NOBUILD:-}" ]]; then
  swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
    -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" ${BASELINE:+-DBASELINE} \
    $(find Sources -name '*.swift' -not -path 'Sources/App/*' | sort) tools/clocksim/main.swift -o "$BIN"
fi
"$BIN" "$@"
