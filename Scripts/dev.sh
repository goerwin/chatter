#!/bin/bash
set -euo pipefail

CHATTER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CHATTER_APP_BUNDLE="$CHATTER_ROOT_DIR/.build/app/Chatter.app"

# Only this checkout's build: the installed app or another worktree's may be in use.
/usr/bin/pkill -f "^$CHATTER_APP_BUNDLE/Contents/MacOS/Chatter" || true
"$CHATTER_ROOT_DIR/Scripts/build-app.sh" debug

# Two running apps that share a chats file overwrite each other's chats.
export CHATTER_CHATS_PATH="${CHATTER_CHATS_PATH:-$CHATTER_ROOT_DIR/.build/dev/chats.json}"
/usr/bin/open -n "$CHATTER_APP_BUNDLE"
