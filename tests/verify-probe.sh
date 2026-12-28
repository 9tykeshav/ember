#!/bin/bash
# Called from verify-order.sh with the same compiled player test executable.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d "$PWD/build/probe.XXXXXX")
trap 'rm -rf "$temp"' EXIT
clip=build/bench-clips/Everyday.mkv
offset() {
    file=$1
    shift
    ffmpeg -nostdin -hide_banner -loglevel error -itsoffset 0.55 -i "$clip" -i "$clip" \
        "$@" -t 7 -c copy "$temp/$file.mkv"
}
offset video -map 0:v
offset early-audio -map 0:v -map 1:a
offset late-audio -map 1:v -map 0:a
EMBER_COMPARE_PROBE=1 build/order-test build/bench-clips/Everyday.{mp4,mkv} "$temp"/*.mkv
