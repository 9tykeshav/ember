#!/bin/bash
# Reordered H.264 with non-silent AAC. Render offscreen and mute before play.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-media.sh
[[ -n "${EMBER_CORE_READY:-}" ]] || ./scripts/build-core.sh
[[ -s build/bench-clips/Bench-VP9.webm ]] || ./tests/bench/clips.sh
if [[ ! -s build/bench-clips/Everyday.mp4 || ! -s build/bench-clips/Everyday.mkv ]]; then
    [[ -s build/bench-clips/Bench-HD.mp4 ]] || ./tests/bench/clips.sh
    ./tests/bench/everyday.sh
fi
clang -O2 -mmacosx-version-min=15.0 -DEMBER_AUDIO_PROBE -DEMBER_TESTS -fobjc-arc \
    -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa -framework QuartzCore \
    -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework IOSurface -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    -framework CoreImage -framework AudioToolbox tests/ReelMediaTest.m native/ReelMedia.m native/EmberSound.m native/EmberThumb.m native/VideoPackets.m native/Bridge.m build/libember.a \
    -o build/order-test
[[ -n "${EMBER_CORE_READY:-}" ]] || ./tests/verify-probe.sh
EMBER_VERIFY_ORDER=1 build/order-test build/bench-clips/Everyday.{mp4,mkv}

# The VP9 benchmark uses silent Opus, the format matrix tests audible PCM separately.
EMBER_VERIFY_ORDER=1 EMBER_SILENT_VP9=1 build/order-test build/bench-clips/Bench-VP9.webm

if [[ "${1:-}" == --hevc || "${1:-}" == --all ]]; then
    ./tests/bench/reordered.sh
    EMBER_VERIFY_ORDER=1 build/order-test build/bench-clips/{Open10,Closed10,Main8,Cinema10}.{mp4,mkv}
fi

if [[ "${1:-}" == --software || "${1:-}" == --all ]]; then
    ./tests/bench/software.sh
    EMBER_VERIFY_ORDER=1 EMBER_SOFTWARE_CASE=1 build/order-test build/bench-clips/{AV1-10.mkv,AV1-8.webm,VP8.webm}
fi
