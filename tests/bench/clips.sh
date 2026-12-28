#!/bin/bash
# Generate isolated, silent, time-stamped comparison files on Apple silicon.
# Requires ffmpeg with drawtext, VideoToolbox, libvpx and libopus, and ffprobe.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/bench-clips
cd build/bench-clips
scratch=$(mktemp -d ./encoding.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
font=/System/Library/Fonts/Supplemental/Arial\ Bold.ttf
test -r "$font"
ff=(ffmpeg -nostdin -hide_banner -v error -y -filter_complex_threads 3)
# The same 720p moving pattern and continuous seconds counter feed every
# encoder. The marker makes one full traversal of its track every two seconds.
clip() {
    local output=$1 duration=$2 size=$3 fmt=$4
    shift 4
    local vf="[0:v]drawbox=x=130:y=185:w=1020:h=350:color=0x081625:t=fill,"
    vf+="drawtext=fontfile=$font:text='%{pts}':fontcolor=white:fontsize=174:x=(w-text_w)/2:y=250,"
    vf+="drawbox=x=180:y=460:w=920:h=32:color=0x45506a:t=fill[plate];"
    vf+="[plate][1:v]overlay=x='180+840*mod(t,2)/2':y=460,"
    vf+="scale=$size:flags=fast_bilinear:out_color_matrix=bt709,format=$fmt[v]"
    "${ff[@]}" -f lavfi -i "testsrc2=size=1280x720:rate=30:duration=$duration" \
        -f lavfi -i "color=c=0xf0da42:s=80x32:r=30:d=$duration" \
        -f lavfi -i "anullsrc=r=48000:cl=stereo:d=$duration" \
        -filter_complex "$vf" -map '[v]' -map 2:a -g 60 -t "$duration" \
        -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv \
        "$@" "$scratch/$output"
    mv "$scratch/$output" "$output"
    ls -lh "$output"
}
clip Bench-HD.mp4 90 1920:1080 yuv420p -c:v h264_videotoolbox -b:v 4M -prio_speed 1 \
    -c:a aac -b:a 96k -movflags +faststart
clip Bench-4K.mp4 90 3840:2160 p010le -c:v hevc_videotoolbox -profile:v main10 -tag:v hvc1 \
    -b:v 9M -prio_speed 1 -c:a aac -b:a 96k -movflags +faststart
"${ff[@]}" -i Bench-4K.mp4 -map 0:v -map 0:a -c copy "$scratch/Bench-4K.mkv"
mv "$scratch/Bench-4K.mkv" Bench-4K.mkv
clip Bench-VP9.webm 36 1280:720 yuv420p -c:v libvpx-vp9 -deadline realtime -speed 8 \
    -threads 3 -row-mt 1 -tile-columns 2 -b:v 1600k -c:a libopus -b:a 64k
for f in Bench-HD.mp4 Bench-4K.mp4 Bench-4K.mkv Bench-VP9.webm; do
    # Count the original container packets directly. FFmpeg 8.0.1's Opus
    # parser can emit a spurious header warning at EOF on silent samples.
    ffprobe -v error -fflags +noparse+nofillin -count_packets \
        -show_entries format=filename,duration,size:stream=codec_name,profile,width,height,r_frame_rate,nb_read_packets,pix_fmt,color_space,color_transfer \
        -of compact "$f"
done
# Check encoded payloads, allowing for container-specific timestamps.
for track in v a; do
    for ext in mp4 mkv; do
        "${ff[@]}" -i "Bench-4K.$ext" -map "0:$track:0" -c copy \
            -f hash -hash sha256 "$scratch/$ext.$track.sha256"
    done
    cmp "$scratch/mp4.$track.sha256" "$scratch/mkv.$track.sha256"
    printf '4K %s packets match in both containers. ' "$track"
    cat "$scratch/mp4.$track.sha256"
done
