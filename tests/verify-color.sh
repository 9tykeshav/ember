#!/bin/bash
# Build the Ember core first. Requires FFmpeg including x264, x265 and libaom.
# These small silent fixtures test signal metadata through the offscreen renderer.
set -euo pipefail
cd "$(dirname "$0")/.."
core="${EMBER_CORE_DIR:-build}"
out="${EMBER_COLOR_OUT:-build/color}"
mkdir -p "$out"
gen() {
    local name=$1
    shift
    ffmpeg -v error -nostdin -y -threads 1 -filter_threads 1 -f lavfi \
        -i 'testsrc2=size=320x180:rate=24:duration=1.5' -an -g 12 -threads:v 2 "$@" "$out/$name"
}
aom=(-c:v libaom-av1 -usage realtime -cpu-used 8 -crf 32)
avc=(-c:v libx264 -preset veryfast -pix_fmt yuv420p)
p3=setparams=colorspace=bt709:color_primaries=smpte432:color_trc=iec61966-2-1
hdr=setparams=colorspace=bt2020nc:color_primaries=bt2020
gen SDR.mp4 "${avc[@]}" -vf setparams=colorspace=bt709:color_primaries=bt709:color_trc=bt709
# Strip all three colors from the bitstream. The MP4 colr atom still supplies them.
gen P3.mp4 "${avc[@]}" -vf "$p3" -movflags +write_colr \
    -bsf:v h264_metadata=colour_primaries=2:matrix_coefficients=2:transfer_characteristics=2
gen HDR10.mp4 -c:v libx265 -preset ultrafast -tag:v hvc1 -pix_fmt yuv420p10le -vf "$hdr:color_trc=smpte2084" \
    -x265-params 'pools=none:frame-threads=1:log-level=error:repeat-headers=1:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,50):max-cll=1000,400'
gen HLG.mkv "${aom[@]}" -pix_fmt yuv420p10le -vf "$hdr:color_trc=arib-std-b67"
gen PQ.mkv "${aom[@]}" -pix_fmt yuv420p10le -vf "$hdr:color_trc=smpte2084"
gen P3.mkv "${aom[@]}" -vf "$p3"
gen Full.mov -c:v mjpeg -q:v 2 -pix_fmt yuvj422p

clang -Oz -fobjc-arc -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 \
    -DEMBER_TESTS -DEMBER_PIXEL_PROBE -Inative -I"$core" -I.tools/av/include \
    -Wl,-rpath,"$PWD/.tools/av/lib" -Wl,-dead_strip .tools/av/lib/libembermedia.1.dylib \
    -framework Cocoa -framework QuartzCore -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework IOSurface -framework VideoToolbox \
    -framework CoreMedia -framework CoreVideo -framework AudioToolbox tests/ColorTest.m \
    native/ReelMedia.m native/EmberSound.m native/VideoPackets.m "$core/libember.a" -o "$out/check"
"$out/check" "$out" | tee "$out/color.csv"
