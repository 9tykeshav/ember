#!/bin/bash
# Run after tests/bench/pixels.sh has generated the three benchmark clips.
set -euo pipefail
cd "$(dirname "$0")/../../.."
report=benchmarks/0.1.4/kernels
temp=$(mktemp -d "$PWD/build/check-p010.XXXXXX")
trap 'rm -rf "$temp"' EXIT
patch -s -o "$temp/check.c" tests/bench/pixels.c < "$report/verify-p010.patch"
clang -arch arm64 -Oz -mmacosx-version-min=15.0 -Wall -Wextra -Ibuild -Inative -I.tools/av/include \
    -Wl,-dead_strip -Wl,-rpath,"$PWD/.tools/av/lib" .tools/av/lib/libembermedia.1.dylib \
    "$temp/check.c" build/libember.a -o "$temp/check"
"$temp/check" build/bench-clips/{AV1-10.mkv,Closed10.mkv,Cinema10.mp4}
