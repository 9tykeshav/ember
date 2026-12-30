#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
d=$(mktemp -d "$PWD/build/clip.XXXXXX")
trap 'rm -rf "$d"' EXIT
clang -Oz -Wall -Wextra -mmacosx-version-min=15.0 -fobjc-arc -Inative \
    tests/ClipTest.m native/EmberClip.m -framework Foundation -framework AVFoundation -framework CoreMedia -o "$d/test"
ff=(ffmpeg -nostdin -v error -y -threads 1)
# Neither boundary is a keyframe. A display matrix simulates a phone recording.
"${ff[@]}" -f lavfi -i testsrc2=s=320x180:r=24:d=6 -f lavfi -i sine=frequency=330:sample_rate=48000:d=6 \
    -c:v libx264 -g 48 -sc_threshold 0 -threads 2 -c:a aac "$d/source.mp4"
"${ff[@]}" -display_rotation 90 -i "$d/source.mp4" -c copy "$d/portrait.m4v"
"$d/test" "$d"
cd "$d"
"${ff[@]}" -ss 1.25 -i source.mp4 -t 2.5 -an -f rawvideo source.yuv
for movie in cut.mov portrait.mov; do
    "${ff[@]}" -noautorotate -i "$movie" -an -f rawvideo clip.yuv
    cmp source.yuv clip.yuv
done
python3 - <<'PY'
import json, subprocess

def audio_packets(name):
    return [p['data_hash'] for p in json.loads(subprocess.check_output([
        'ffprobe', '-v', 'error', '-of', 'json', '-select_streams', 'a:0',
        '-show_packets', '-show_data_hash', 'sha256', name]))['packets']]

original = audio_packets('source.mp4')
for name, rotation, length in [('cut.mov', 0, 2.5), ('portrait.mov', 90, 2.5), ('tail.mov', 0, 1.25)]:
    info = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-of', 'json',
                                               '-show_streams', '-show_format', name]))
    video, audio = [next(t for t in info['streams'] if t['codec_type'] == k) for k in ('video', 'audio')]
    assert video['codec_name'] == 'h264' and audio['codec_name'] == 'aac'
    assert abs(float(info['format']['duration']) - length) < 0.005
    assert abs(float(audio['duration']) - length) < 0.025
    packets = audio_packets(name)
    assert any(original[i:i + len(packets)] == packets for i in range(len(original)))
    assert next((s['rotation'] for s in video.get('side_data_list', []) if 'rotation' in s), 0) == rotation
print('PASS 60 decoded frames at a non-keyframe cut, AAC packet passthrough, phone rotation and end clamping')
PY
