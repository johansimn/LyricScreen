#!/bin/zsh
# Builds LyricScreen.app into ./build. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "${0:A:h}"

APP=build/LyricScreen.app
# The 26.5 SDK: in the 27 SDK SwiftUI's @State is a macro whose plugin only ships with Xcode.
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ ! -f build/AppIcon.icns || tools/make-icon/main.swift -nt build/AppIcon.icns ]]; then
  swiftc -sdk "$SDK" -target arm64-apple-macos26.0 -module-cache-path build/ModuleCache tools/make-icon/main.swift -o build/make-icon
  rm -rf build/AppIcon.iconset && build/make-icon build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

swiftc -O -swift-version 5 -sdk "$SDK" -target arm64-apple-macos26.0 \
  -module-cache-path build/ModuleCache \
  -framework AppKit -framework SwiftUI -framework QuartzCore -framework IOKit \
  -framework NaturalLanguage -framework MapKit -framework CoreLocation \
  $(find Sources -name '*.swift' | sort) \
  -o "$APP/Contents/MacOS/LyricScreen"

cp Info.plist "$APP/Contents/Info.plist"
[[ -f build/AppIcon.icns ]] && cp build/AppIcon.icns "$APP/Contents/Resources/" || true
if [[ -d Resources ]]; then
  ditto Resources "$APP/Contents/Resources"
fi

codesign --force --sign - --identifier local.lyricscreen.app "$APP"
echo "Built $APP"
