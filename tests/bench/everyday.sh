#!/bin/bash
# Regular H.264 with reordered pictures and non-silent AAC. No personal media.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/bench-clips
cd build/bench-clips
ffmpeg -nostdin -hide_banner -v error -y -i Bench-HD.mp4 \
  -f lavfi -i 'aevalsrc=0.005*sin(2*PI*196*t)|0.005*sin(2*PI*293*t):s=48000:d=40' \
  -map 0:v:0 -map 1:a:0 -t 40 -c:v libx264 -threads 4 -pix_fmt yuv420p -preset veryfast -crf 22 -bf 3 -g 60 \
  -c:a aac -b:a 128k -movflags +faststart Everyday.mp4
ffmpeg -v error -nostdin -y -i Everyday.mp4 -map 0 -c copy Everyday.mkv
ffmpeg -v error -nostdin -y -i Everyday.mp4 -an -c:v copy -movflags +faststart Silent.mp4
ffprobe -v error -show_entries stream=index,codec_name,has_b_frames,pix_fmt,width,height,nb_frames -of compact Everyday.mp4
