#!/bin/bash
# Runs `swift build` or `swift test` with SwiftPM's caches inside .build, so nothing outside
# the repository is read or written. Extra arguments go to swift.
set -euo pipefail

CHATTER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CHATTER_BUILD_DIR="$CHATTER_ROOT_DIR/.build"
mkdir -p "$CHATTER_BUILD_DIR/module-cache" "$CHATTER_BUILD_DIR/spm-cache" "$CHATTER_BUILD_DIR/spm-config" "$CHATTER_BUILD_DIR/spm-security"

command="$1"
shift
exec env SWIFTPM_MODULECACHE_OVERRIDE="$CHATTER_BUILD_DIR/module-cache" swift "$command" \
    --package-path "$CHATTER_ROOT_DIR" \
    --cache-path "$CHATTER_BUILD_DIR/spm-cache" \
    --config-path "$CHATTER_BUILD_DIR/spm-config" \
    --security-path "$CHATTER_BUILD_DIR/spm-security" \
    --manifest-cache local \
    --disable-sandbox \
    "$@"
