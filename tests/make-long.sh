#!/bin/bash
# A two-hour 4K timeline with the same packets in both containers. The eight
# seconds of simple moving shapes repeat to keep disk and encoding costs small.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
cd build/fixtures
scratch=$(mktemp -d ./long.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
python3 - "$scratch" <<'PY'
import sys
from pathlib import Path
out=Path(sys.argv[1])
def stamp(t):
    return f'{t//3600:02}:{t//60%60:02}:{t%60:02}'
with (out/'lines.srt').open('w') as f:
    for n in range(3600):
        text = 'Last lighthouse' if n==3598 else f'Marker {n+1}'
        f.write(f'{n+1}\n{stamp(2*n)},120 --> {stamp(2*n+1)},960\n{text}\n\n')
with (out/'metadata').open('w') as f:
    f.write(';FFMETADATA1\n')
    for i in range(12):
        f.write(f'[CHAPTER]\nTIMEBASE=1/1000\nSTART={600000*i}\nEND={600000*(i+1)}\ntitle=Chapter {i+1}\n')
PY
ff=(ffmpeg -nostdin -v error -y -filter_complex_threads 2)
"${ff[@]}" -f lavfi -i 'color=0x081224:s=3840x2160:r=24:d=8' \
    -f lavfi -i 'color=0xff7441:s=400x400:r=24:d=8' \
    -f lavfi -i 'sine=frequency=196:sample_rate=16000:duration=8,volume=0.02' \
    -f lavfi -i 'sine=frequency=293:sample_rate=16000:duration=8,volume=0.02' \
    -filter_complex "[0][1]overlay=x='1720+1450*sin(t*PI/4)':y='880+740*cos(t*PI/4)'[v]" \
    -map '[v]' -map 2 -map 3 -c:v hevc_videotoolbox -pix_fmt p010le -profile:v main10 \
    -g 48 -b:v 200k -tag:v hvc1 -c:a aac -b:a 16k "$scratch/tile.mp4"
[[ $(stat -f %z "$scratch/tile.mp4") -lt 550000 ]] || { echo 'Refusing oversized test data'; exit 1; }
"${ff[@]}" -stream_loop 899 -i "$scratch/tile.mp4" -i "$scratch/lines.srt" -f ffmetadata -i "$scratch/metadata" \
   -map 0:v -map 0:a -map 1:s -map_chapters 2 -metadata:s:a:0 language=eng -metadata:s:a:1 language=fra \
   -c copy -c:s mov_text -movflags +faststart -t 7200 Long.mp4
"${ff[@]}" -i Long.mp4 -map 0:v -map 0:a -map 0:s -map_chapters 0 -c copy -c:s srt Long.mkv
ls -lh Long.{mkv,mp4}
