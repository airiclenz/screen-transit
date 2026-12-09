#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BINARY_NAME="screen-transit"
INSTALL_DIR="/usr/local/bin"
CONFIG_DIR="$HOME/.config/screen-transit"
CONFIG_FILE="$CONFIG_DIR/config.yaml"
PLIST_NAME="com.screen-transit.agent"
PLIST_SOURCE="$SCRIPT_DIR/launchd/$PLIST_NAME.plist"
PLIST_DEST="$HOME/Library/LaunchAgents/$PLIST_NAME.plist"
CERT_NAME="Screen Transit Local"
SIGNING_SCRIPT="screen-transit-signing.sh"

VERSION=$(cat "$SCRIPT_DIR/VERSION")

# Refuse to install alongside a Homebrew install — both register LaunchAgents
# under different labels (sh.brew.screen-transit, or homebrew.mxcl.screen-transit
# on Homebrew before 7, vs. com.screen-transit.agent),
# so launchctl runs both daemons simultaneously and they race on Bluetooth events.
if command -v brew >/dev/null 2>&1 \
        && brew list --formula 2>/dev/null | grep -q '^screen-transit$'; then
    echo "ERROR: screen-transit is already installed via Homebrew."
    echo "       Running ./deploy.sh alongside the brew install would create"
    echo "       two competing daemons. Uninstall the brew version first:"
    echo ""
    echo "         brew uninstall airiclenz/tap/screen-transit"
    echo ""
    echo "       Then re-run ./deploy.sh."
    exit 1
fi

if ! security find-identity -p codesigning 2>/dev/null \
        | grep -q "\"$CERT_NAME\""; then
    read -s -p "Login keychain password (for code-signing setup): " KEYCHAIN_PASS
    echo
fi

sudo -v

# The version constant is generated from the VERSION file at build time by the
# GenerateVersion SwiftPM build-tool plugin — VERSION is the single source of truth.
echo "==> Building $BINARY_NAME v$VERSION (release)..."
swift build -c release --package-path "$SCRIPT_DIR"

echo "==> Setting up code signing..."
# Scope the secret to this single invocation (not `export`ed) so it isn't
# inherited by the whole deploy.sh child tree (sudo, swift build, plugins).
ST_KEYCHAIN_PASS="${KEYCHAIN_PASS:-}" \
    "$SCRIPT_DIR/$SIGNING_SCRIPT" "$SCRIPT_DIR/.build/release/$BINARY_NAME"
unset KEYCHAIN_PASS

echo "==> Stopping existing agent..."
launchctl unload "$PLIST_DEST" 2>/dev/null || true

echo "==> Installing binary to $INSTALL_DIR/$BINARY_NAME..."
sudo install -m 755 \
    "$SCRIPT_DIR/.build/release/$BINARY_NAME" \
    "$INSTALL_DIR/$BINARY_NAME"

# `--init` (and `--init --reset`, the fix for a broken signing cert) runs the
# signing script from the folder of the running binary, so install it there.
echo "==> Installing $SIGNING_SCRIPT to $INSTALL_DIR..."
sudo install -m 755 \
    "$SCRIPT_DIR/$SIGNING_SCRIPT" \
    "$INSTALL_DIR/$SIGNING_SCRIPT"

if [ ! -f "$CONFIG_FILE" ]; then
    # Single-source the template: the freshly built binary owns the default
    # config (InitService), so deploy.sh no longer embeds its own copy.
    echo "==> Creating default config at $CONFIG_FILE..."
    "$SCRIPT_DIR/.build/release/$BINARY_NAME" --write-default-config
    CONFIG_CREATED=1
fi

echo "==> Installing launchd agent..."
mkdir -p "$HOME/Library/LaunchAgents"
cp "$PLIST_SOURCE" "$PLIST_DEST"

echo "==> Starting agent..."
launchctl load "$PLIST_DEST"

echo ""
echo "==> $BINARY_NAME deployed and running."
echo "    Logs: tail -f ~/Library/Logs/screen-transit/\$(date +%Y-%m-%d).log"
echo "    Reload after config change: launchctl kickstart -k gui/\$(id -u)/$PLIST_NAME"

if [ "${CONFIG_CREATED:-0}" = "1" ]; then
    echo ""
    echo "NOTE: A default config was created at $CONFIG_FILE"
    echo "      Edit it with your device values, then reload the agent."
fi
