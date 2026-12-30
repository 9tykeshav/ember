#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p build/art .tools
./scripts/build-media.sh
if [[ ! -f build/art/Ember.icns || scripts/art.swift -nt build/art/Ember.icns ]]; then
    swiftc -O scripts/art.swift -o build/artwork
    build/artwork build/art
    iconutil -c icns build/art/Ember.iconset
fi
./scripts/build-core.sh
extra=()
app=dist/Ember.app
if [[ "${1:-}" == test ]]; then
    app=build/EmberTests.app
    extra+=(-DEMBER_TESTS)
fi
out="$app/Contents"
mkdir -p "$out"/{MacOS,Resources,Frameworks}
cp native/Info.plist "$out/"
cp build/art/{Dusk.jpg,Mark.png,Ember.icns} "$out/Resources/"
rm -f "$out/Resources/Orbit.mkv"
cp LICENSE "$out/Resources/Ember-LICENSE.txt"
cp THIRD-PARTY-NOTICES.txt .tools/av/share/FFmpeg-LGPL-2.1.txt .tools/av/share/dav1d-LICENSE.txt .tools/blood/UNICODE-LICENSE.txt "$out/Resources/"
cp .tools/blood/LICENSE "$out/Resources/Blood-LICENSE.txt"
# Remove the five former framework copies when updating an existing bundle.
rm -f "$out/Frameworks"/{libavcodec.62,libavformat.62,libavutil.60,libswscale.9,libswresample.6}.dylib
cp .tools/av/lib/libembermedia.1.dylib "$out/Frameworks/"
clang -mmacosx-version-min=15.0 -arch arm64 -Oz -fobjc-arc -Wall -Wextra -Wno-unused-parameter \
    ${extra[@]+"${extra[@]}"} -Ibuild -I.tools/av/include -Wl,-dead_strip -Wl,-rpath,@executable_path/../Frameworks \
    -framework Cocoa -framework QuartzCore -framework AVFoundation -framework VideoToolbox -framework CoreMedia -framework CoreVideo \
    -framework AudioToolbox -framework CoreAudio -framework IOSurface -framework AVKit -framework MediaPlayer -framework UniformTypeIdentifiers -framework CoreImage -framework CoreGraphics \
    .tools/av/lib/libembermedia.1.dylib native/*.m build/libember.a -o "$out/MacOS/Ember"
strip -x "$out/MacOS/Ember"
# Set EMBER_SIGN_ID to a "Developer ID Application" identity for a build that
# can be notarized. The default is an ad hoc signature for local use.
if [[ -n "${EMBER_SIGN_ID:-}" && "${1:-}" != test ]]; then
    codesign --force --options runtime --timestamp --sign "$EMBER_SIGN_ID" "$out/Frameworks/libembermedia.1.dylib"
    codesign --force --options runtime --timestamp --sign "$EMBER_SIGN_ID" "$app"
else
    codesign --force --sign - --timestamp=none "$app"
fi
codesign --verify --deep --strict "$app"
du -sh "$out/MacOS/Ember" "$app"
if [[ "${1:-}" == test ]]; then
    [[ -f build/fixtures/Orbit.mkv && -f build/fixtures/Small.mp4 && -f build/fixtures/Portrait.mp4 ]] || ./tests/make-fixtures.sh
    EMBER_TEST=1 "$out/MacOS/Ember"
elif [[ "${1:-}" == package ]]; then
    # Never ship test hooks, fixtures or build paths.
    if strings - "$out/MacOS/Ember" | grep -E "EMBER_(TEST|PLAYBACK_BENCH|NO_DRAIN)|/Users/"; then
        echo "Test hooks or local paths in the release build" >&2; exit 1
    fi
    ditto -c -k --keepParent --sequesterRsrc "$app" dist/Ember-macOS-arm64.zip
    stage=$(mktemp -d "$PWD/build/package.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    ditto -x -k dist/Ember-macOS-arm64.zip "$stage"
    codesign --verify --deep --strict "$stage/Ember.app"
    mkdir -p "$stage/Ember/.tools/av-src"
    cp -R README.md LICENSE CHANGELOG.md Mac-video-player-research.md Player-demand.md THIRD-PARTY-NOTICES.txt .gitignore workspace.blood scripts tests modules native benchmarks docs "$stage/Ember/"
    find "$stage/Ember" -type d -name __pycache__ -prune -exec rm -rf {} +
    cp .tools/av-src/{ffmpeg-8.1.4,dav1d-1.6.0}.tar.xz "$stage/Ember/.tools/av-src/"
    ditto -c -k --keepParent --norsrc "$stage/Ember" dist/Ember-source.zip
    ditto -c -k --keepParent --norsrc benchmarks dist/Ember-benchmarks-M2.zip
    (cd dist && shasum -a 256 Ember-macOS-arm64.zip Ember-source.zip Ember-benchmarks-M2.zip > SHA256SUMS)
    stat -f '%N %z bytes' "$out/MacOS/Ember" dist/Ember-macOS-arm64.zip
    find "$app" -type f -exec stat -f %z {} + | awk '{n+=$1} END {print "Total app",n,"bytes"}'
fi
