#!/bin/bash
# Synthetic fixtures only. File replacements happen in a disposable directory.
set -euo pipefail
cd "$(dirname "$0")/.."
core=${EMBER_CORE:-build}
d=$(mktemp -d "$core/engine.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -fobjc-arc \
    -DEMBER_TESTS -DEMBER_SOUND_TEST -Inative -I"$core" -I.tools/av/include \
    -Wl,-rpath,"$PWD/.tools/av/lib" -Wl,-dead_strip .tools/av/lib/libembermedia.1.dylib \
    -framework Cocoa -framework QuartzCore -framework AVFoundation -framework AudioToolbox \
    -framework CoreAudio -framework IOSurface -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    tests/EngineTest.m native/ReelMedia.m native/EmberSound.m native/VideoPackets.m "$core/libember.a" -o "$d/test"
"$d/test" "$d" "$@"
