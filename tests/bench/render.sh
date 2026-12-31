#!/bin/bash
# Exercise the pull callback without connecting an audio device.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build
clang -arch arm64 -Oz -fobjc-arc -mmacosx-version-min=15.0 tests/bench/render.m \
    -framework AVFoundation -framework CoreAudio -framework AudioToolbox \
    -framework CoreMedia -framework QuartzCore -framework Foundation -o build/bench-render
build/bench-render
