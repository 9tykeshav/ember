#!/bin/bash
# Use the same Blood runtime and exported media policy in the app and native tests.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
if [[ ! -x .tools/blood/blood ]]; then
    mkdir -p .tools/blood
    archive=.tools/compiler.tar.gz
    curl -fsSL --retry 3 https://github.com/anomalyco/blood/releases/download/v0.0.25/blood-0.0.25-macos-arm64.tar.gz -o "$archive"
    echo "d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566  $archive" | shasum -a 256 --check
    tar -xzf "$archive" -C .tools/blood
fi
stage=$(mktemp -d "$PWD/build/core.XXXXXX")
trap 'rm -rf "$stage"' EXIT
.tools/blood/blood build ember --emit staticlib --emit-header "$stage/ember.h" --opt z -o "$stage/libember.a"
mv "$stage"/{ember.h,libember.a} build/
