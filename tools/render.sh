#!/bin/zsh
# Renders frames of a style to PNGs: tools/render.sh <style> <outdir> [times...]
set -euo pipefail
cd "${0:A:h}/.."
BIN=${RENDER_BIN:-build/render-tool}
mkdir -p "${BIN:h}"
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  $(find Sources -name '*.swift' -not -path 'Sources/App/*' | sort) tools/render/main.swift -o "$BIN"
"$BIN" "$@"
