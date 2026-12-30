#!/bin/bash
# Run after building the Ember core. Pass --bench to time 4K in-memory scans.
set -euo pipefail
if [[ $# -gt 0 && ($# -ne 1 || "$1" != --bench) ]]; then echo "Usage: $0 [--bench]" >&2; exit 2; fi
cd "$(dirname "$0")/.."
d=$(mktemp -d "$PWD/build/croptest.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -fobjc-arc \
    -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa -framework QuartzCore \
    -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework IOSurface \
    -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    tests/CropTest.m native/{EmberCrop,ReelMedia,EmberSound,VideoPackets,Bridge}.m build/libember.a -o "$d/test"
ff=(ffmpeg -nostdin -v error -y)
make_clip() {
    "${ff[@]}" -f lavfi -i "color=teal:s=$1:r=24:d=1,pad=640:360:(ow-iw)/2:(oh-ih)/2" \
        -c:v libx264 -threads 2 -pix_fmt yuv420p "$d/$2.mp4"
}
make_clip 640x288 letterbox
make_clip 192x360 pillarbox
make_clip 640x360 plain
"${ff[@]}" -display_rotation 90 -i "$d/pillarbox.mp4" -c copy "$d/rotated.mp4"
"$d/test" "$d" "$@"
