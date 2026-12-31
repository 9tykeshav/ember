#!/bin/bash
# Run after building the Blood core. Compare demuxed frame boundaries against
# independently decoded pictures, including a long variable-frame-rate gap.
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d "$PWD/build/frames.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -fobjc-arc \
    -Inative -Ibuild -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa tests/FrameTimesTest.m \
    native/EmberFrameTimes.m native/Bridge.m build/libember.a -o "$d/test"
ff=(ffmpeg -nostdin -v error -y)
"${ff[@]}" -f lavfi -i 'testsrc2=s=160x96:r=24000/1001:d=28' \
    -vf "select='not(between(n,72,179))'" -fps_mode vfr -c:v libx264 -threads 2 \
    -g 36 -bf 3 -x264-params 'b-adapt=0:scenecut=0' "$d/hold.mp4"
"${ff[@]}" -i "$d/hold.mp4" -c copy "$d/hold.mkv"
"${ff[@]}" -i "$d/hold.mp4" -c copy -output_ts_offset 11 "$d/offset.ts"
for clip in "$d"/{hold.mp4,hold.mkv,offset.ts}; do
    ffprobe -v error -select_streams v:0 -show_entries format=start_time:frame=best_effort_timestamp_time,pict_type \
        -of json "$clip" | python3 -c '
import json, sys
sample=json.load(sys.stdin)
origin=float(sample["format"]["start_time"])
frames=sample["frames"]
assert any(f["pict_type"]=="B" for f in frames)
for picture in frames: print(float(picture["best_effort_timestamp_time"])-origin)
' >"$d/reference"
    "$d/test" "$clip" "$d/reference"
done
