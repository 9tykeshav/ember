#!/bin/bash
# Prerequisites: a built Ember core, tests/bench/everyday.sh, reordered.sh and software.sh.
# Only our synthetic fixtures are used. The window stays offscreen with volume zero.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${EMBER_RATE_OUT:-build/ratecheck}
mkdir -p "$out"
if [[ $# == 0 ]]; then
    set -- build/bench-clips/{Everyday.mp4,Silent.mp4,AV1-8.webm,AV1-10.mkv,VP8.webm,Cinema10.mkv}
fi
for clip in "$@"; do
    [[ -s "$clip" ]] || { echo "Generate $clip with the scripts in tests/bench first." >&2; exit 2; }
done
clang -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -DEMBER_TESTS -fobjc-arc \
    -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" -Wl,-dead_strip \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa -framework QuartzCore \
    -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework IOSurface -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    -framework AudioToolbox tests/RateTest.m native/ReelMedia.m native/EmberSound.m native/VideoPackets.m build/libember.a \
    -o "$out/rates"
"$out/rates" "$@" | tee "$out/results.csv"
