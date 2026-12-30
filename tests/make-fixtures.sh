#!/bin/bash
# Local original video, two low-level stereo tones, real chapter and subtitle tracks.
# Requires the command-line ffmpeg with libx264, libvpx and libopus.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/fixtures
cd build/fixtures
scratch=$(mktemp -d ./generate.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat >"$scratch/chapters" <<'EOF'
;FFMETADATA1
title=Orbit
[CHAPTER]
TIMEBASE=1/1000
START=0
END=4000
title=First light
[CHAPTER]
TIMEBASE=1/1000
START=4000
END=8000
title=Totality
[CHAPTER]
TIMEBASE=1/1000
START=8000
END=12000
title=Return
EOF
cat > "$scratch/embedded.srt" <<'EOF'
1
00:00:00,500 --> 00:00:02,500
Is that our last sunrise?

2
00:00:03,000 --> 00:00:05,400
I left my suitcase on the moon.

3
00:00:05,800 --> 00:00:07,800
Look, the stars are out.

4
00:00:08,000 --> 00:00:11,700
You can keep the suitcase.
EOF
cat > Extra.srt <<'EOF'
1
00:00:00,000 --> 00:00:04,000
<font color="#FFFFFF">Primo contatto</font>

2
00:00:04,000 --> 00:00:08,000
L’eclissi è totale.

3
00:00:08,000 --> 00:00:12,000
È tornata la luce.
EOF

# Compute the star and corona once. A dark disk then traverses its face.
corona="st(0,hypot(X-640,Y-342)-166);st(1,max(0,ld(0)));"
sky="color=black:s=1280x720:r=24:d=0.04,format=gbrp,geq=r='"
sky+="$corona"'min(255,12+182*exp(-ld(1)/58)+128*exp(-ld(1)/6)+30*exp(-ld(1)/280))'
sky+="'":g="'$corona"'min(255,10+52*exp(-ld(1)/37)+130*exp(-ld(1)/3)+max(-ld(0),0)*0.55)'"'"
sky+=:b="'$corona"'min(255,26+22*exp(-ld(1)/80)+80*exp(-ld(1)/5)+max(-ld(0),0)*0.7)'"'"
sky+=",format=yuv420p,loop=loop=287:size=1:start=0,setpts=N/(24*TB)[sky];"
moon="color=0x070717:s=340x340:r=24:d=0.04,format=yuva420p,geq=lum='lum(X,Y)':cb='cb(X,Y)':cr='cr(X,Y)':a='255*clip(164-hypot(X-170,Y-170),0,1)'[moon];"
motion="[sky][moon]overlay=x='470+(t-6)*54':y='172-(t-6)*12',noise=alls=3:allf=u:all_seed=22"
ff=(ffmpeg -nostdin -hide_banner -loglevel error -y -filter_threads 2 -filter_complex_threads 2 -threads 2)
tone() {
    printf 'sine=frequency=%d:sample_rate=48000:duration=12,volume=0.08,afade=t=in:d=0.2,afade=t=out:st=11.8:d=0.2,pan=stereo|c0=c0|c1=c0' "$1"
}
"${ff[@]}" -f lavfi -i "$(tone 220)" -f lavfi -i "$(tone 330)" \
    -f srt -i "$scratch/embedded.srt" -f ffmetadata -i "$scratch/chapters" \
    -filter_complex "$sky$moon$motion[video]" \
    -map '[video]' -map 0:a -map 1:a -map 2:s -map_metadata 3 -map_chapters 3 \
    -metadata:s:a:0 language=eng -metadata:s:a:1 language=ita -metadata:s:s:0 language=eng \
    -c:v libx264 -threads:v 2 -pix_fmt yuv420p -crf 18 -preset veryfast -g 48 \
    -c:a aac -b:a 96k -c:s mov_text -movflags +faststart -t 12 Orbit.mp4
"${ff[@]}" -i Orbit.mp4 -map 0:v -map 0:a -map 0:s -map_chapters 0 \
    -c copy -c:s srt -metadata:s:s:0 language=eng Orbit.mkv
"${ff[@]}" -i Orbit.mp4 -map 0:v -map 0:a:0 -map_chapters -1 -vf scale=640:360 \
    -c:v libvpx-vp9 -threads:v 2 -speed 5 -g 48 -b:v 0 -crf 25 -c:a libopus -b:a 80k Orbit.webm
# Small 4:3 video and a phone-style recording with a display matrix.
"${ff[@]}" -f lavfi -i 'color=c=teal:s=320x240:r=24:d=3' -c:v libx264 -threads:v 2 Small.mp4
"${ff[@]}" -display_rotation 90 -i Orbit.mp4 -map 0:v:0 -map_chapters -1 -c copy -t 2 Portrait.mp4
ls -lh Orbit.{mp4,mkv,webm} Extra.srt Small.mp4 Portrait.mp4
