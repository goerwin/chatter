#!/bin/bash
# Writes the README's settings and shortcuts tables from the built app.
# `make test` fails while either is out of date.
set -euo pipefail

CHATTER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$CHATTER_ROOT_DIR/.build/app/Chatter.app/Contents/MacOS/Chatter"
README="$CHATTER_ROOT_DIR/README.md"

# Replaces the lines between a section's markers with the app's output.
replace_section() {
    local name="$1" table
    table="$(mktemp)"
    "$APP" "--print-$name" > "$table"
    awk -v table="$table" -v name="$name" '
        $0 ~ "<!-- " name ":end -->" { skipping = 0 }
        !skipping { print }
        $0 ~ "<!-- " name ":start" { while ((getline line < table) > 0) print line; skipping = 1 }
    ' "$README" > "$README.tmp"
    mv "$README.tmp" "$README"
    rm -f "$table"
}

replace_section settings
replace_section shortcuts
