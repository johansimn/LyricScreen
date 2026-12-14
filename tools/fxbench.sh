#!/bin/zsh
# Real-window 120 Hz benchmark of styles: tools/fxbench.sh [seconds] [WxH] [styles...]
set -euo pipefail
cd "${0:A:h}/.."
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path build/ModuleCache $(find Sources -name '*.swift' -not -path 'Sources/App/*' | sort) tools/fxbench/main.swift -o build/fxbench
build/fxbench "$@"
