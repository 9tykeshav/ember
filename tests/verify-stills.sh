#!/bin/bash
# Run after building the Ember core. All test files are generated locally.
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d "$PWD/build/stills.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -fobjc-arc \
    -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa -framework CoreImage \
    -framework CoreVideo tests/StillsTest.m native/EmberStills.m native/Bridge.m build/libember.a -o "$d/test"
ff=(ffmpeg -nostdin -v error -y)
"${ff[@]}" -f lavfi -i 'color=red:s=320x180:r=24:d=0.5[a];color=lime:s=320x180:r=24:d=0.5[b];color=blue:s=320x180:r=24:d=0.5[c];color=white:s=320x180:r=24:d=2.5[d];[a][b][c][d]concat=n=4:v=1:a=0' \
    -c:v libx264 -threads 2 -g 48 -sc_threshold 0 "$d/source.mp4"
"${ff[@]}" -i "$d/source.mp4" -c copy "$d/source.mkv"
"${ff[@]}" -i "$d/source.mp4" -c:v libvpx-vp9 -threads 2 -speed 5 -g 48 "$d/source.webm"
if [[ "${1:-}" == --long ]]; then
    "$d/test" "$d" "$PWD/build/fixtures"
else
    "$d/test" "$d"
fi
