#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION=$(cat "$SCRIPT_DIR/VERSION")

# Refresh the committed Version.swift from VERSION, but only when the content
# differs — an unconditional rewrite would dirty the git tree on every build.
VERSION_FILE="$SCRIPT_DIR/Sources/screen-transit/Version.swift"
VERSION_CONTENT="// Auto-generated from VERSION by build.sh — do not edit manually.
let appVersion = \"$VERSION\""

if [ "$(cat "$VERSION_FILE" 2>/dev/null)" != "$VERSION_CONTENT" ]; then
    printf '%s\n' "$VERSION_CONTENT" > "$VERSION_FILE"
fi

swift build -c release --package-path "$SCRIPT_DIR"
