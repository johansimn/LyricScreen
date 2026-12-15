#!/bin/zsh
# Timing tests for the new Visualizers: line hand-off and Liquid Glass lens fade (no window): tools/fxtest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Core/Lyrics.swift Sources/Core/StyleSample.swift \
  Sources/Styles/Effects/LineHandoff.swift Sources/Styles/Effects/LiquidGlassTiming.swift \
  tools/fxtest/main.swift -o build/fxtest
build/fxtest
