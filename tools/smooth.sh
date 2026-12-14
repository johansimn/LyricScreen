#!/bin/zsh
# Smoothness probe for a style: tools/smooth.sh <style> [from] [seconds] [fps]
# Set NOBUILD=1 to reuse the last build (several probes in parallel must each use their own
# SMOOTH_BIN and MODULE_CACHE, or build once and share the binary with NOBUILD=1).
set -euo pipefail
cd "${0:A:h}/.."
BIN=${SMOOTH_BIN:-build/smooth-tool}
mkdir -p "${BIN:h}"
if [[ -z "${NOBUILD:-}" ]]; then
  swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
    -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
    $(find Sources -name '*.swift' -not -path 'Sources/App/*' | sort) tools/smooth/main.swift -o "$BIN"
fi
"$BIN" "$@"
