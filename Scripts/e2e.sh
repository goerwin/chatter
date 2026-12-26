#!/bin/bash
# Runs Tests/E2E on a copy of the app with its own bundle ID and home folder, so it never touches
# your chats, settings or Claude account. Its windows come to the front while it runs.
# CHATTER_E2E_SCREENSHOTS=<folder> saves a screenshot there for each failed check.
set -euo pipefail

CHATTER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CHATTER_E2E_DIR="$(mktemp -d "${TMPDIR:-/tmp}/chatter-e2e.XXXXXX")"
CHATTER_E2E_APP="$CHATTER_E2E_DIR/Chatter.app"
CHATTER_E2E_HOME="$CHATTER_E2E_DIR/home"
CHATTER_E2E_BUNDLE_ID=com.goerwin.Chatter.e2e

clean_up() {
    /usr/bin/pkill -f "$CHATTER_E2E_APP" || true
    /usr/bin/defaults delete "$CHATTER_E2E_BUNDLE_ID" >/dev/null 2>&1 || true
    rm -rf "$CHATTER_E2E_DIR"
}
trap clean_up EXIT

"$CHATTER_ROOT_DIR/Scripts/build-app.sh" debug
swiftc "$CHATTER_ROOT_DIR/Tests/E2E/app.swift" -o "$CHATTER_E2E_DIR/app"

# LSEnvironment also reaches the app when `Chatter send` starts it.
ditto "$CHATTER_ROOT_DIR/.build/app/Chatter.app" "$CHATTER_E2E_APP"
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleIdentifier $CHATTER_E2E_BUNDLE_ID" \
    -c "Add :LSEnvironment dict" \
    -c "Add :LSEnvironment:CFFIXED_USER_HOME string $CHATTER_E2E_HOME" \
    "$CHATTER_E2E_APP/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$CHATTER_E2E_APP"
/usr/bin/defaults delete "$CHATTER_E2E_BUNDLE_ID" >/dev/null 2>&1 || true

mkdir -p "$CHATTER_E2E_HOME/.config/chatter" "$CHATTER_E2E_HOME/.local/bin"
# No real Claude has a model with this name.
echo '{ "models": [{ "source": "claudeCode", "id": "e2e", "name": "E2E" }] }' > "$CHATTER_E2E_HOME/.config/chatter/config.json"
# A stand-in for Claude Code that answers "First question" with "First answer".
cat > "$CHATTER_E2E_HOME/.local/bin/claude" <<'CLAUDE'
#!/bin/sh
word="$(grep -o '[A-Z][a-z]* question' | tail -1 | cut -d ' ' -f 1)"
echo '{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"'"$word"' answer"}}}'
echo '{"type":"result","subtype":"success","is_error":false}'
CLAUDE
chmod +x "$CHATTER_E2E_HOME/.local/bin/claude"

python3 -Iu "$CHATTER_ROOT_DIR/Tests/E2E/e2e.py" "$CHATTER_E2E_APP" "$CHATTER_E2E_BUNDLE_ID" "$CHATTER_E2E_HOME" "$CHATTER_E2E_DIR/app"
