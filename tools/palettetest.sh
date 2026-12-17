#!/bin/zsh
# Palette tests: True Match and Vibrant readability, hue match and white-cover accents: tools/palettetest.sh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path "${MODULE_CACHE:-build/ModuleCache}" \
  Sources/Core/OKLab.swift Sources/Core/AlbumColors.swift Sources/Audio/VisualDynamics.swift Sources/Render/StyleKit.swift \
  tools/palettetest/main.swift -o build/palettetest
build/palettetest
