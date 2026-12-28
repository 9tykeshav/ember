#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
cd build/fixtures
# Use the exact same video and audio packets in both container formats.
cat > paired.srt <<'TEXT'
1
00:00:00,140 --> 00:00:02,100
Who has the suitcase?

2
00:00:02,200 --> 00:00:05,720
Meet at the lighthouse.
TEXT
ffmpeg -nostdin -v error -y -f lavfi -i 'testsrc2=size=3840x2160:rate=30:duration=6' \
    -f lavfi -i 'sine=frequency=196:sample_rate=48000:duration=6,volume=0.06' \
    -f lavfi -i 'sine=frequency=293:sample_rate=48000:duration=6,volume=0.06' \
    -i paired.srt -map 0 -map 1 -map 2 -map 3 -metadata:s:a:0 language=eng -metadata:s:a:1 language=fra \
    -c:v hevc_videotoolbox -pix_fmt p010le -profile:v main10 -g 60 -b:v 15M -tag:v hvc1 -c:a aac -c:s mov_text -movflags +faststart paired.mp4
ffmpeg -nostdin -v error -y -i paired.mp4 -map 0 -c copy -c:s srt paired.mkv
rm paired.srt
# Independent 1080p fixture for the process launch test.
ffmpeg -nostdin -v error -y -f lavfi -i 'testsrc2=size=1920x1080:rate=30:duration=6' \
    -f lavfi -i 'sine=frequency=196:sample_rate=48000:duration=6,volume=0.01' \
    -c:v h264_videotoolbox -b:v 5M -c:a aac -movflags +faststart FullHD.mp4
