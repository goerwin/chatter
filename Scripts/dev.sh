#!/bin/bash
set -euo pipefail

FLOATER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLOATER_APP_BUNDLE="$FLOATER_ROOT_DIR/build/Floater.app"

/usr/bin/killall -TERM Floater >/dev/null 2>&1 || true
"$FLOATER_ROOT_DIR/Scripts/build-app.sh" debug

/usr/bin/open -n "$FLOATER_APP_BUNDLE"
