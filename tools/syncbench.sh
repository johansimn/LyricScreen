#!/bin/zsh
# Audio-sync benchmark over many songs and seeds: tools/syncbench.sh [songs] [seedsPerSong] [scenario...]
#   BASELINE=1  run the original aligner (tools/syncbench/baseline) for comparison
#   NOBUILD=1   reuse the last binary;  LINES=n sung lines per play;  PRIOR=s prior mean;  VERBOSE=1
set -euo pipefail
cd "${0:A:h}/.."
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
if [[ -n "${BASELINE:-}" ]]; then
  BIN=build/syncbench-baseline; ALIGN=(tools/syncbench/baseline/LyricAligner.swift tools/syncbench/baseline/VocalOnsets.swift); FLAGS=(-D BASELINE)
else
  BIN=build/syncbench; ALIGN=(Sources/Audio/LyricAligner.swift Sources/Audio/VocalOnsets.swift); FLAGS=()
fi
mkdir -p build
if [[ -z "${NOBUILD:-}" ]]; then
  swiftc -O -swift-version 5 -sdk "$SDK" -target arm64-apple-macos26.0 -module-cache-path build/ModuleCache $FLAGS \
    Sources/Core/Lyrics.swift Sources/Core/WordTiming.swift $ALIGN tools/syncbench/main.swift -o "$BIN"
fi
"$BIN" "$@"
