#!/bin/bash
# Non-silent stereo and regular B-pictures. A CRA can precede pictures
# presented before it, which distinguishes these cases from simple IDRs.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/bench-clips
cd build/bench-clips
temp=$(mktemp -d ./hevc.XXXXXX)
trap 'rm -rf "$temp"' EXIT
ff=(ffmpeg -nostdin -v error -threads 1 -filter_threads 1)
encode() {
    local name="$1" size="$2" open="$3" length="$4" format="$5"
    if [[ ! -s "$name.mp4" ]]; then
        "${ff[@]}" -f lavfi -i "testsrc2=size=1280x720:rate=30:duration=$length" \
          -f lavfi -i "aevalsrc=0.005*sin(2*PI*196*t)|0.005*sin(2*PI*293*t):s=48000:d=$length" \
          -vf "scale=$size:flags=fast_bilinear:out_color_matrix=bt709" -pix_fmt "$format" \
          -c:v libx265 -preset ultrafast -crf 26 -threads:v 2 \
          -x265-params "pools=none:frame-threads=2:lookahead-threads=0:wpp=0:bframes=3:keyint=60:min-keyint=60:scenecut=0:open-gop=$open:colorprim=bt709:transfer=bt709:colormatrix=bt709:log-level=error" \
          -color_range tv -colorspace bt709 -color_trc bt709 -color_primaries bt709 \
          -tag:v hvc1 -c:a aac -b:a 128k -threads:a 1 -movflags +faststart "$temp/$name.mp4"
        mv "$temp/$name.mp4" "$name.mp4"
    fi
    if [[ ! -s "$name.mkv" ]]; then
        "${ff[@]}" -i "$name.mp4" -map 0 -c copy "$temp/$name.mkv"
        mv "$temp/$name.mkv" "$name.mkv"
    fi
    ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,profile,has_b_frames,width,height,pix_fmt -of compact "$name.mp4"
}
encode Open10 1280:720 1 9 yuv420p10le
encode Closed10 1920:1080 0 25 yuv420p10le
encode Main8 1920:1080 1 9 yuv420p
encode Cinema10 3840:2160 1 23 yuv420p10le
