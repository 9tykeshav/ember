#!/bin/bash
# Compare each parser against the same generated inputs and benchmark code.
set -euo pipefail
cd "$(dirname "$0")/../../.."
report=benchmarks/0.1.4/kernels
temp=$(mktemp -d "$PWD/build/check-parser.XXXXXX")
trap 'rm -rf "$temp"' EXIT
compiler="$PWD/.tools/blood/blood"
for build in before after; do
    dest="$temp/$build"
    mkdir -p "$dest/modules"
    cp workspace.blood "$dest/"
    cp -R modules/captions "$dest/modules/"
    if [[ "$build" == before ]]; then
        cp "$report/parser-0.1.3.blood.txt" "$dest/modules/captions/lib.blood"
    fi
    echo "$build"
    (cd "$dest" && "$compiler" bench -k parse --samples 15 --warmup-ms 50 --min-ms 100)
done
