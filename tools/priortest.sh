#!/bin/zsh
# Learned player-offset prior on the stored per-song measurements: tools/priortest.sh [syncDir]
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path build/ModuleCache Sources/Audio/LyricAligner.swift tools/priortest/main.swift -o build/priortest
build/priortest "$@"
