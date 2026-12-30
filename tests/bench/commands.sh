#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
./scripts/build-core.sh >&2
clang -arch arm64 -Oz -mmacosx-version-min=15.0 -fobjc-arc -Wall -Wextra -Wno-unused-parameter \
    -Ibuild -Inative -Wl,-dead_strip -framework Cocoa native/EmberCommands.m native/Bridge.m \
    tests/bench/commands.m build/libember.a -o build/bench-commands
build/bench-commands
