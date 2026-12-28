#!/bin/bash
# Run after the app build and tests/bench/software.sh. Compile a temporary
# copy of the same media library with dav1d size optimization.
set -euo pipefail
cd "$(dirname "$0")/../../.."
report=benchmarks/0.1.4/kernels
temp=$(mktemp -d "$PWD/build/check-decoder.XXXXXX")
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/scripts" "$temp/.tools/av-src"
cp .tools/av-src/*.tar.xz .tools/av-src/*.whl "$temp/.tools/av-src/"
cp scripts/media.exports "$temp/scripts/"
sed 's/CFLAGS="-arch arm64 -mcpu=apple-m1 -O2"/CFLAGS="-arch arm64 -Oz"/' \
    scripts/build-media.sh > "$temp/scripts/build-media.sh"
grep -q 'CFLAGS="-arch arm64 -Oz"' "$temp/scripts/build-media.sh"
bash "$temp/scripts/build-media.sh" >&2

compile() {
    local av="$1" name="$2"
    clang -O2 -Wall -mmacosx-version-min=15 -I"$av/include" -Wl,-rpath,"$av/lib" \
        "$av/lib/libembermedia.1.dylib" "$report/decoder.c" -o "$temp/$name"
}
compile "$temp/.tools/av" normal
compile "$PWD/.tools/av" variant
echo 'label,round,clip,decoder,threads,delay,n,open_ms,open_cpu,frame_ms,frame_cpu,p99_ms,max_ms,peak_MB,hash'
for i in {1..6}; do
    if (( i % 2 )); then pair=(normal variant); else pair=(variant normal); fi
    for file in AV1-10.mkv AV1-8.webm; do
        for build in "${pair[@]}"; do
            printf '%s,%s,' "$build" "$i"
            "$temp/$build" "build/bench-clips/$file" 1 0 456
        done
    done
done
