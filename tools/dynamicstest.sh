#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 5 -module-cache-path build/ModuleCache Sources/Audio/VisualDynamics.swift tools/dynamicstest/main.swift -o build/dynamicstest
build/dynamicstest
