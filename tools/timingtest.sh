#!/bin/zsh
# Timing regression tests: clock slew/seek/pause behavior and onset alignment: tools/timingtest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Render/Clock.swift Sources/Audio/VisualDynamics.swift Sources/Render/StyleKit.swift Sources/Audio/LyricAligner.swift \
  tools/timingtest/main.swift -o build/timingtest
build/timingtest
