#!/bin/bash
# Exercise the actual player without a user file or system volume change.
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d "$PWD/build/speech.XXXXXX")
trap 'rm -rf "$d"' EXIT
python3 - "$d" <<'PY'
import math, pathlib, struct, sys, wave

folder=pathlib.Path(sys.argv[1])
def stamp(ms):
    return f"00:00:{ms//1000:02},{ms%1000:03}"
with wave.open(str(folder/'sound.wav'),'wb') as f, (folder/'lines.srt').open('w') as lines:
    f.setparams((2,2,48000,0,'NONE',''))
    sound=bytearray(22*48000*4)
    for i,at in enumerate([2000,5600,7100,9500,13500,15100,17400,20000]):
        lines.write(f"{i+1}\n{stamp(at-1000)} --> {stamp(at-200)}\nLine {i}\n\n")
        for sample in range(at*48,(at+800)*48):
            v=int(8000*math.sin(math.tau*300*sample/48000))
            struct.pack_into('<hh',sound,4*sample,v,-v)
    f.writeframes(sound)
PY
ffmpeg -nostdin -v error -y -f lavfi -i 'color=gray:s=320x180:r=24:d=22' \
    -i "$d/sound.wav" -f lavfi -i 'anullsrc=r=48000:d=22' -i "$d/lines.srt" \
    -map 0:v -map 1:a -map 2:a -map 3:s -c:v libx264 -threads 2 -g 24 \
    -c:a aac -disposition:a:0 default -disposition:a:1 0 -c:s mov_text "$d/speech.mp4"
EMBER_TEST=1 EMBER_SPEECH="$d/speech.mp4" build/EmberTests.app/Contents/MacOS/Ember
