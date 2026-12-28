#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
./scripts/build-media.sh >&2
./scripts/build-core.sh >&2
if [[ $# == 0 ]]; then
    ./tests/bench/software.sh >&2
    ./tests/bench/reordered.sh >&2
    set -- build/bench-clips/{AV1-10.mkv,Closed10.mkv,Cinema10.mp4}
fi
clang -arch arm64 -Oz -mmacosx-version-min=15.0 -Wall -Wextra -Ibuild -Inative -I.tools/av/include \
    -Wl,-dead_strip -Wl,-rpath,"$PWD/.tools/av/lib" .tools/av/lib/libembermedia.1.dylib \
    tests/bench/pixels.c build/libember.a -o build/bench-pixels
build/bench-pixels "$@"
