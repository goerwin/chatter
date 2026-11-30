#!/bin/bash
set -euo pipefail

CHATTER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CHATTER_APP_BUNDLE="$CHATTER_ROOT_DIR/.build/app/Chatter.app"

/usr/bin/killall -TERM Chatter >/dev/null 2>&1 || true
"$CHATTER_ROOT_DIR/Scripts/build-app.sh" debug

/usr/bin/open -n "$CHATTER_APP_BUNDLE"
