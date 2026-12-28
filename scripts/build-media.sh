#!/bin/bash
# Local playback only. No external codec packs, Homebrew dependencies or network protocols.
set -euo pipefail
cd "$(dirname "$0")/.."
dav1d=dav1d-1.6.0
version=8.1.4
sha=8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
name="ffmpeg-$version"
archive="$name.tar.xz"
base="$PWD/.tools/av-src"
prefix="$PWD/.tools/av"
exports="$PWD/scripts/media.exports"
fingerprint=$(cat scripts/build-media.sh "$exports" | shasum -a 256 | awk '{print $1}')
if [[ -f "$prefix/.stamp" && "$(cat "$prefix/.stamp")" == "$fingerprint" ]]; then
    [[ -e "$prefix/share/dav1d-LICENSE.txt" && -e "$prefix/include/libavformat/avformat.h" &&
       -e "$prefix/share/FFmpeg-LGPL-2.1.txt" && -e "$prefix/lib/libembermedia.1.dylib" ]] && exit 0
fi
mkdir -p "$base"
cd "$base"
if [[ ! -f "$archive" ]]; then
    # The pinned SHA-256 is for the archive verified against FFmpeg's release signing key.
    curl -fsSL --retry 2 --max-time 45 "https://ffmpeg.org/releases/$archive" -o "$archive.part" ||
        curl -fsSL --retry 2 "https://distfiles.alpinelinux.org/distfiles/edge/$archive" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
printf '%s  %s\n' "$sha" "$archive" | shasum -a 256 --check
# Verified upstream source plus local, build-only tools. Do not run pip or
# install packages into the system Python. The wheels never ship in Ember.
fetch() {
    local url="$1" hash="$2" file="${1##*/}"
    if [[ ! -f "$file" ]]; then
        curl -fsSL --retry 2 --max-time 45 "$url" -o "$file.part"
        printf '%s  %s\n' "$hash" "$file.part" | shasum -a 256 --check
        mv "$file.part" "$file"
    else
        printf '%s  %s\n' "$hash" "$file" | shasum -a 256 --check
    fi
}
fetch "https://download.videolan.org/pub/videolan/dav1d/1.6.0/$dav1d.tar.xz" \
    bf6e056c1260cd0de03bacc41a49c738809750c7c3544ec2629070dc512562b7
wheels=https://files.pythonhosted.org/packages
meson=meson-1.10.2-py3-none-any.whl
ninja=ninja-1.13.0-py3-none-macosx_10_9_universal2.whl
pkgconf=pkgconf-3.0.7.post0-py3-none-macosx_11_0_arm64.whl
fetch "$wheels/0b/78/7d049e63e624d51d0065191dae101a1e36d5d3a2360633772d9ad8afb2d5/$meson" \
    5f84ef186e6e788d9154db63620fc61b3ece69f643b94b43c8b9203c43d89b36
fetch "$wheels/3c/74/d02409ed2aa865e051b7edda22ad416a39d81a84980f544f8de717cab133/$ninja" \
    fa2a8bfc62e31b08f83127d1613d10821775a0eb334197154c4d6067b7068ff1
fetch "$wheels/bf/67/fcd20a9e78fd6bba952e982a86e98e0240a95a216143eab389cbef045d43/$pkgconf" \
    47cbf6889d84297b9a4e1741ae016daa4e198f3ec8bab7ce74554cc50b77cce4

stage=$(mktemp -d "$base/build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
tar -xf "$archive" -C "$stage"
tar -xf "$dav1d.tar.xz" -C "$stage"
mkdir "$stage/tools"
unzip -q "$meson" -d "$stage/tools"
unzip -p "$ninja" '*/scripts/ninja' > "$stage/tools/ninja"
unzip -p "$pkgconf" 'pkgconf/.bin/pkgconf' > "$stage/tools/pkg-config"
chmod +x "$stage/tools/ninja" "$stage/tools/pkg-config"
cd "$stage"
export PATH="$stage/tools:/usr/bin:/bin:/usr/sbin:/sbin"
export PYTHONPATH="$stage/tools" PYTHONNOUSERSITE=1
export PKG_CONFIG_PATH=""
export MACOSX_DEPLOYMENT_TARGET=15.0
export LC_ALL=C
# Keep NEON and both 8- and 16-bit implementations for 8/10/12-bit AV1.
CC=clang CFLAGS="-arch arm64 -mcpu=apple-m1 -O2" python3 -m mesonbuild.mesonmain setup dav-build "$dav1d" \
    --prefix=/usr --libdir=lib --default-library=static --buildtype=plain --wrap-mode=nodownload \
    -Db_ndebug=true -Denable_tests=false -Denable_tools=false -Dtrim_dsp=true
DESTDIR="$stage/dav-root" ninja -C dav-build -j2 install
cd "$stage/$name"
export PKG_CONFIG_LIBDIR=../dav-root/usr/lib/pkgconfig PKG_CONFIG_SYSROOT_DIR=../dav-root
pkg-config --modversion dav1d
# Install under a temporary DESTDIR so local workspace paths never enter the configure string.
./configure --prefix=/usr --install-name-dir=@rpath --arch=arm64 --target-os=darwin \
  --cc=clang --extra-cflags="-arch arm64 -mmacosx-version-min=15.0" \
  --extra-ldflags="-arch arm64 -mmacosx-version-min=15.0 -Wl,-dead_strip" \
  --disable-autodetect --disable-gpl --disable-nonfree --disable-version3 \
  --disable-everything --enable-static --disable-shared --enable-pic --disable-debug --disable-doc \
  --disable-avdevice --disable-avfilter --disable-programs --disable-network --disable-large-tests \
  --enable-small --optflags=-Oz --enable-pthreads --enable-zlib --enable-bzlib --disable-iconv \
  --enable-libdav1d --enable-decoder=libdav1d --enable-videotoolbox --enable-swscale --enable-swresample \
  --enable-protocol=file \
  --enable-demuxer=matroska,mov,avi,asf,mpegps,mpegts,mpegvideo,flv,ogg,mp3,wav,flac,aac,srt,webvtt,ass \
  --enable-parser=aac,aac_latm,ac3,av1,dca,flac,h264,hevc,mpeg4video,mpegaudio,mpegvideo,opus,vorbis,vp8,vp9,vc1 \
  --enable-decoder=h264,hevc,vp8,vp9,theora,mpeg4,mpeg1video,mpeg2video,flv,h263,prores,mjpeg,wmv1,wmv2,wmv3,vc1,av1 \
  --enable-decoder=aac,aac_latm,ac3,eac3,dca,opus,mp2float,mp3float,vorbis,flac,alac,wmav1,wmav2 \
  --enable-decoder=pcm_s8,pcm_u8,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_s32be,pcm_f32le,pcm_f32be \
  --enable-decoder=srt,subrip,movtext,webvtt,ass,ssa,text \
  --enable-hwaccel=h264_videotoolbox,hevc_videotoolbox,vp9_videotoolbox,prores_videotoolbox,av1_videotoolbox,mpeg2_videotoolbox
grep -q '^#define CONFIG_GPL 0' config.h
grep -q '^#define CONFIG_NETWORK 0' config.h
grep -q '^#define CONFIG_H264_VIDEOTOOLBOX_HWACCEL 1' config_components.h
grep -q '^#define CONFIG_HEVC_VIDEOTOOLBOX_HWACCEL 1' config_components.h
grep -q '^#define CONFIG_AV1_VIDEOTOOLBOX_HWACCEL 1' config_components.h
grep -q '^#define CONFIG_LIBDAV1D_DECODER 1' config_components.h
make -j2
make install DESTDIR="$stage/install"
out="$stage/install/usr"
# Keep FFmpeg replaceable independently of Ember. With one shared image,
# ld can strip unused APIs across libraries while retaining each registered
# decoder, demuxer, accelerated path and any implementation they reference.
lib="$out/lib/libembermedia.1.dylib"
clang -dynamiclib -arch arm64 -mmacosx-version-min=15.0 \
    -install_name @rpath/libembermedia.1.dylib -compatibility_version 1 -current_version 1 \
    -Wl,-dead_strip,-dead_strip_dylibs -Wl,-exported_symbols_list,"$exports" \
    -L"$out/lib" -lavformat -lavcodec -lswscale -lswresample -lavutil \
    "$stage/dav-root/usr/lib/libdav1d.a" -lz -lbz2 \
    -framework VideoToolbox -framework CoreFoundation -framework CoreMedia \
    -framework CoreVideo -framework CoreServices -o "$lib"
strip -x "$lib"
codesign --sign - --force --timestamp=none "$lib"
codesign --verify --strict "$lib"
nm -gUj "$lib" | sort | diff -u "$exports" -
otool -L "$lib" | tail -n +2 | awk '$1 !~ /^(@rpath\/|\/System\/Library\/|\/usr\/lib\/)/ {print "Unexpected library:",$1; exit 1}'
# Archive files and pkg-config describe build inputs only.
mv "$out/lib" "$stage/static"
mkdir "$out/lib"
mv "$stage/static/libembermedia.1.dylib" "$out/lib/"
mkdir -p "$out/share"
cp COPYING.LGPLv2.1 "$out/share/FFmpeg-LGPL-2.1.txt"
cp "$stage/$dav1d/COPYING" "$out/share/dav1d-LICENSE.txt"
echo "$fingerprint" > "$out/.stamp"
mkdir -p "$prefix"
cp -RP "$out/." "$prefix/"
du -h "$prefix"/lib/*.*.dylib
