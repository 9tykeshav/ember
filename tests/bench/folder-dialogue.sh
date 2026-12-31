#!/bin/bash
# After ./scripts/build.sh test, run this from a normal terminal.
set -euo pipefail
cd "$(dirname "$0")/../.."
core=${EMBER_CORE:-build}
native=${EMBER_NATIVE:-native}
clang -arch arm64 -Oz -mmacosx-version-min=15.0 -fobjc-arc -Wall -Wextra -Wno-unused-parameter \
    -I"$core" -I"$native" -I.tools/av/include -Wl,-dead_strip -Wl,-rpath,"$PWD/.tools/av/lib" \
    -framework Cocoa .tools/av/lib/libembermedia.1.dylib tests/bench/folder-dialogue.m \
    "$native/Bridge.m" "$core/libember.a" -o "$core/folder-dialogue"
"$core/folder-dialogue"
