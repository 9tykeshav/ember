#!/bin/bash
# All test clips are generated locally. No user library access or system volume changes.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh test
EMBER_TEST=1 EMBER_REVIEW=1 build/EmberTests.app/Contents/MacOS/Ember
./tests/verify-clip.sh
./tests/verify-stills.sh
./tests/verify-engine.sh
./tests/verify-speech.sh
./tests/verify-library.sh
./tests/verify-frames.sh
EMBER_TEST=1 EMBER_TOOLS=1 build/EmberTests.app/Contents/MacOS/Ember
./tests/verify-crop.sh
export PATH="$PWD/.tools/blood:$PATH"
blood check
blood lint
blood test --release
[[ -f build/fixtures/paired.mp4 && -f build/fixtures/paired.mkv && -f build/fixtures/FullHD.mp4 ]] || ./tests/make-4k.sh
./scripts/media-test.sh
if [[ "${1:-}" == --full ]]; then
    clang -Oz -fobjc-arc -mmacosx-version-min=15.0 -Inative tests/RouteTest.m native/EmberRoute.m \
        -framework Cocoa -framework QuartzCore -framework AVKit -framework AVFoundation -framework CoreMedia -o build/route-test
    build/route-test build/fixtures/Orbit.mp4
    python3 tests/check-audio.py
    ./tests/bench/render.sh
    ./tests/bench/folder-dialogue.sh
    # Force a rejection on launch and on seek. Verify all reference frames
    # again after the general decoder takes over.
    EMBER_REJECT_OPEN=1 build/media-test build/fixtures/paired.mp4
    EMBER_REJECT_SEEK=1 build/media-test build/fixtures/paired.mkv
    # Verify that changing tracks delivers actual samples across more codecs.
    ffmpeg -nostdin -v error -y -i build/fixtures/paired.mkv -map 0 \
        -c copy -c:a ac3 build/fixtures/Dolby.mkv
    ffmpeg -nostdin -v error -y -i build/fixtures/Orbit.webm -i build/fixtures/paired.mp4 \
        -map 0:v -map 1:a -t 6 -map_chapters -1 -c:v copy -c:a libopus build/fixtures/Voices.webm
    build/media-test build/fixtures/Dolby.mkv build/fixtures/Voices.webm
    [[ -f build/fixtures/Long.mp4 && -f build/fixtures/Long.mkv ]] || ./tests/make-long.sh
    EMBER_TEST=1 EMBER_LONG=1 build/EmberTests.app/Contents/MacOS/Ember
    blood bench -k queue --samples 15 --warmup-ms 50 --min-ms 100
    blood bench -k dialogue_transcript --samples 15 --warmup-ms 50 --min-ms 100
    blood bench -k search --samples 15 --warmup-ms 50 --min-ms 100
    python3 tests/launch.py build/fixtures/{FullHD.mp4,paired.mkv,paired.mp4}
fi
