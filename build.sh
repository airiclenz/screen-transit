#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# The version constant is generated from the VERSION file at build time by the
# GenerateVersion SwiftPM build-tool plugin — VERSION is the single source of truth.
swift build -c release --package-path "$SCRIPT_DIR"
