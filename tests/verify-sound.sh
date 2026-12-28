#!/bin/bash
set -euo pipefail
# Requires a built Ember core and media library. All tracks use generated chirps.
cd "$(dirname "$0")/.."
core=${EMBER_CORE:-build}
d=$(mktemp -d "$core/sound.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -DEMBER_SOUND_TEST -fobjc-arc \
    -Inative -I"$core" -I.tools/av/include -Wl,-rpath,"$PWD/.tools/av/lib" -Wl,-dead_strip \
    .tools/av/lib/libembermedia.1.dylib -framework Cocoa -framework QuartzCore \
    -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework IOSurface -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    -framework AudioToolbox tests/SoundTest.m native/ReelMedia.m native/EmberSound.m native/VideoPackets.m "$core/libember.a" \
    -o "$d/sound"
ff=(ffmpeg -nostdin -v error -y -threads 1 -f lavfi -i testsrc2=s=320x180:r=24:d=6)
audio() {
    local base=$1 channels=$2 layout=$3 expr=""
    for ((i=0; i<channels; ++i)); do
        local freq=$((base + 43*i))
        expr+="${expr:+|}0.03*sin(2*PI*($freq*t+7*t*t))"
    done
    ff+=(-f lavfi -i "aevalsrc=$expr:s=48000:d=6:c=$layout")
}
audio 133 2 stereo
audio 317 2 stereo
"${ff[@]}" -map 0:v -map 1:a -map 2:a -c:v libx264 -g 24 -preset ultrafast -threads 2 -c:a aac -b:a 160k "$d/stereo.mp4"
ff=(ffmpeg -nostdin -v error -y -i "$d/stereo.mp4")
audio 120 6 '5.1'
audio 203 8 '7.1'
audio 257 6 '5.1(side)'
"${ff[@]}" -map 0:v -map 1:a -map 2:a -map 3:a -c:v copy -threads 1 -c:a flac "$d/surround.mkv"
for f in "$d/stereo.mp4" "$d/surround.mkv"; do
    for i in 1 2 3; do
        [[ $i == 3 && "$f" == *.mp4 ]] && continue
        ffmpeg -v error -nostdin -y -i "$f" -map "0:$i" -f f32le "$f.$i"
    done
done
"$d/sound" "$d/stereo.mp4"
"$d/sound" "$d/surround.mkv"
