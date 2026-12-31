#!/bin/bash
# No user movies, saved files or real folders are used.
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d "$PWD/build/library.XXXXXX")
trap 'rm -rf "$d"' EXIT
cp build/fixtures/Orbit.mp4 "$d/Part 2.mp4"
cp build/fixtures/Orbit.mkv "$d/Part 10.mkv"
cp build/fixtures/Extra.srt "$d/Part 10.it.srt"
cp build/fixtures/Extra.srt "$d/Part 2.trailer.srt"
ln -s "$d/Part 10.mkv" "$d/Part 20.mkv"
mkdir "$d/Subfolder"
cp build/fixtures/Orbit.mkv "$d/Subfolder/Part 30.mkv"
EMBER_TEST=1 EMBER_LIBRARY="$d" build/EmberTests.app/Contents/MacOS/Ember
