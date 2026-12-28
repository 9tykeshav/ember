#!/bin/bash
# AV1 exercises software decoding on the M2. VP8 is an 8-bit control.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/bench-clips
cd build/bench-clips
temp=$(mktemp -d ./software.XXXXXX)
trap 'rm -rf "$temp"' EXIT
encode() {
    local name="$1" format="$2"
    shift 2
    if [[ ! -s "$name" ]]; then
        ffmpeg -nostdin -v error -threads 1 -filter_threads 1 \
          -f lavfi -i 'testsrc2=size=1280x720:rate=24:duration=24' \
          -f lavfi -i 'aevalsrc=0.005*sin(2*PI*196*t)|0.005*sin(2*PI*293*t):s=48000:d=24' \
          -pix_fmt "$format" "$@" -threads:v 2 -g 48 -c:a libopus -b:a 112k -threads:a 1 "$temp/$name"
        mv "$temp/$name" "$name"
    fi
    ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height,pix_fmt -of compact "$name"
}
encode AV1-10.mkv yuv420p10le -c:v libaom-av1 -usage realtime -cpu-used 8 -crf 36 -row-mt 1
encode AV1-8.webm yuv420p -c:v libaom-av1 -usage realtime -cpu-used 8 -crf 36 -row-mt 1
encode VP8.webm yuv420p -c:v libvpx -deadline realtime -cpu-used 8 -b:v 2M
