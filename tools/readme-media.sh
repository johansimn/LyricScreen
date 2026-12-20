#!/bin/zsh
# Makes the README's pictures and clips from a tools/capture4k.sh recording:
#   tools/capture4k.sh ~/Captures/raw
#   tools/readme-media.sh ~/Captures/raw ~/Captures/out
# Writes docs/media/real/styles/*.jpg (1920 × 1080) and docs/media/real/lyricscreen-41-styles-wall.jpg
# into the repo, and into <out>: the inline clips (1080p60, each under 10 MB so GitHub plays them
# in the page), LyricScreen-4K-41-Styles.mp4 (3840 × 2160, 60 fps) and LyricScreen-4K-Stills.zip.
set -euo pipefail
cd "${0:A:h}/.."
RAW=${1:?capture folder}
OUT=${2:?output folder}
mkdir -p "$OUT/inline" "$OUT/stills/LyricScreen-4K-Stills"
EDIT=build/capture4k-edit
swiftc -O -swift-version 5 -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -target arm64-apple-macos26.0 \
  -module-cache-path build/ModuleCache tools/capture4k/edit.swift -o "$EDIT"

# README pictures and the wall.
"$EDIT" stills "$RAW" docs/media/real/styles --width 1920 --quality 0.84
"$EDIT" wall "$RAW" docs/media/real/lyricscreen-41-styles-wall.jpg

# Full-resolution stills for the release.
"$EDIT" stills "$RAW" "$OUT/stills/LyricScreen-4K-Stills" --width 3840 --quality 0.95
rm -f "$OUT/LyricScreen-4K-Stills.zip"
(cd "$OUT/stills" && ditto -c -k --norsrc --noextattr --keepParent LyricScreen-4K-Stills ../LyricScreen-4K-Stills.zip)

# An inline clip at 1080p60 that GitHub plays in the page: as close under 10 MB as it gets, since
# the encoder lands below or above the bitrate it is given.
inline() {
  local name=$1 styles=$2 cap=9.3 size=0
  for attempt in 1 2 3 4; do
    "$EDIT" clip "$RAW" "$OUT/inline/$name.mp4" --styles "$styles" --size 1920x1080 --mbps 20 --max-mb $cap
    size=$(stat -f %z "$OUT/inline/$name.mp4")
    (( size < 9800000 && size > 8900000 )) && return 0
    cap=$(( cap * 9.35e6 / size ))
  done
  (( size < 9800000 )) && return 0
  echo "$name is still 10 MB or more"; return 1
}
# Seconds into each capture: the line starts at 0.4 and ends at 4.2. Showpieces that leave the
# screen their own way show the end of the line (EXIT) or all of it.
SING=0.4-2.4
EXIT=2.2-4.6
inline ls-highlights "aurora@$SING,hyperspace@$SING,fireworks@$EXIT,stainedGlass@$EXIT,flame@$SING,slime@0.2-2.6,djBooth@$SING,japanMap@$SING"
inline ls-kinetic-type "ship@0.2-3.4,fisheye@0.2-3.4,visual@0.2-3.4,fisheyeVisual@0.2-3.4"
inline ls-motion-scenes "codestyle@$SING,codestyleVisual@$SING,branches@$SING,web@$SING,constellation@$SING,typeset@$SING,typesetInverted@$SING"
inline ls-phone-screens "messages@0.2-2.8,money@0.2-2.8,map@0.2-2.8,japanMap@0.2-2.8,notifications@0.2-2.8"
inline ls-visualizers-1 "aurora@$SING,ink@$SING,neon@$SING,matrix@$SING,vinyl@$SING,stardust@$SING,prism@$SING"
inline ls-visualizers-2 "rain@$SING,orbit@$SING,scope@$SING,liquidGlass@$SING,halo@$SING,spatial@$SING"
inline ls-showpieces-1 "construction@$SING,cables@$SING,hyperspace@$SING,flame@$SING,origami@$SING,mosaic@$EXIT,djBooth@$SING"
inline ls-showpieces-2 "darts@$SING,slime@0.2-4.7,cereal@0.2-4.7,stainedGlass@$EXIT,fireworks@$EXIT"

# Every style in 4K, start to end of its line.
"$EDIT" clip "$RAW" "$OUT/LyricScreen-4K-41-Styles.mp4" --size 3840x2160 --mbps 40 --from 0.2 --to 4.7
ls -l "$OUT" "$OUT/inline"
