#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
./scripts/build-media.sh
./scripts/build-core.sh
if [[ $# == 0 ]]; then
    [[ -f build/fixtures/paired.mkv && -f build/fixtures/paired.mp4 ]] || ./tests/make-4k.sh
    printf 'invalid video' > build/fixtures/unreadable.bad
    set -- build/fixtures/paired.{mkv,mp4} build/fixtures/unreadable.bad
fi
clang -O2 -mmacosx-version-min=15.0 -DEMBER_AUDIO_PROBE -fobjc-arc -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" .tools/av/lib/libembermedia.1.dylib -framework Cocoa -framework QuartzCore -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework IOSurface -framework VideoToolbox -framework CoreMedia -framework CoreVideo -framework CoreImage -framework AudioToolbox tests/ReelMediaTest.m native/ReelMedia.m native/EmberSound.m native/EmberThumb.m native/VideoPackets.m native/Bridge.m build/libember.a -o build/media-test
build/media-test "$@"
