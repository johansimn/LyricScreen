#!/bin/zsh
# Launch LyricScreen with Preview frozen at an exact check frame:
#   tools/previewframe.sh 8.108          # demo-loop seconds
#   tools/previewframe.sh 973 frame      # 120 fps frame (t = frame / 120)
# Uses build/LyricScreen.app from build.sh. Quit a running LyricScreen first.
set -euo pipefail
cd "${0:A:h}/.."
app="build/LyricScreen.app/Contents/MacOS/LyricScreen"
[[ -x "$app" ]] || { print -u2 "Run build.sh first: $app is missing"; exit 1; }
if [[ "${2:-}" == "frame" ]]; then
  export LYRICSCREEN_PREVIEW_FRAME="${1:?frame number}"
else
  export LYRICSCREEN_PREVIEW_T="${1:?time in seconds}"
fi
exec "$app"
