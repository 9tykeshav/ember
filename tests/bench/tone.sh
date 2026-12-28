#!/bin/bash
# Keep the existing 4K video bitstream, replace the silence with two quiet tones.
set -euo pipefail
cd "$(dirname "$0")/../../build/bench-clips"
ffmpeg -nostdin -v error -y -i Bench-4K.mp4 \
    -f lavfi -i 'aevalsrc=0.005*sin(2*PI*196*t)|0.005*sin(2*PI*293*t):s=48000:d=90' \
    -map 0:v:0 -map 1:a:0 -c:v copy -tag:v hvc1 -c:a aac -b:a 128k -movflags +faststart Bench-Tones.mp4
