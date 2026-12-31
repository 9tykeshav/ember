#!/bin/bash
# Run after ./scripts/verify.sh --full has built the core and both long clips.
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d "$PWD/build/bench-frames.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -fobjc-arc \
    -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa tests/FrameTimesTest.m \
    native/EmberFrameTimes.m native/Bridge.m build/libember.a -o "$d/test"
"$d/test" --bench build/fixtures/Long.{mp4,mkv}
