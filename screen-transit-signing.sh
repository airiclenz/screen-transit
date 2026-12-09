#!/bin/bash
set -euo pipefail

CERT_NAME="Screen Transit Local"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"
BINARY="${1:-}"

# Take the keychain password out of the exported environment at once, so it
# is not inherited by codesign, sudo or anything else this script runs.
KEYCHAIN_PASS="${ST_KEYCHAIN_PASS:-}"
unset ST_KEYCHAIN_PASS

# Temp folders, removed on exit. Both start empty so `set -u` is satisfied
# on every path, including the one that only signs.
TMPDIR_CERT=""
TMPDIR_SIGN=""
cleanup() {
    if [ -n "$TMPDIR_CERT" ]; then rm -rf "$TMPDIR_CERT"; fi
    if [ -n "$TMPDIR_SIGN" ]; then rm -rf "$TMPDIR_SIGN"; fi
}
trap cleanup EXIT

# ----- helpers ------------------------------------------------------------

# Count codesigning identities matching CERT_NAME.
# Note: no -v on find-identity — self-signed certs without an explicit
# trust setting are filtered out by -v but codesign accepts them fine.
count_identities() {
    security find-identity -p codesigning 2>/dev/null \
        | grep -c "\"$CERT_NAME\"" || true
}

# SHA-1 of the first matching identity, used to disambiguate codesign when
# duplicates exist (`codesign -s "$NAME"` fails with "ambiguous" otherwise).
first_identity_hash() {
    security find-identity -p codesigning 2>/dev/null \
        | grep "\"$CERT_NAME\"" | head -1 | awk '{print $2}'
}

# Hash-based purge — `delete-certificate -c <name>` fails with "ambiguous"
# when multiple certs share the common name, so loop by SHA-1 instead.
purge_all_certs() {
    while hash=$(security find-certificate -c "$CERT_NAME" -Z 2>/dev/null \
            | awk '/SHA-1/{print $NF; exit}'); [ -n "$hash" ]; do
        security delete-certificate -Z "$hash" 2>/dev/null || break
    done
    # Catch any private keys whose identity link survived the cert deletion.
    while security delete-identity -c "$CERT_NAME" >/dev/null 2>&1; do :; done
}

sign_binary() {
    local binary="$1"
    local hash
    hash=$(first_identity_hash)
    if [ -z "$hash" ]; then
        echo "ERROR: No codesigning identity found for $CERT_NAME"
        exit 1
    fi
    local dir
    dir="$(dirname "$binary")"
    if [ -w "$dir" ]; then
        if codesign -s "$hash" -f "$binary" 2>&1; then
            echo "==> Signed: $binary"
        else
            echo "ERROR: codesign failed for $binary."
            exit 1
        fi
        return
    fi
    sign_binary_with_sudo "$binary" "$hash"
}

# codesign writes a temp file next to the binary and renames it, so it needs
# write access to the binary's folder. A deploy.sh install lives in the
# root-owned /usr/local/bin. Sign a copy as this user (the identity is in this
# user's login keychain, so codesign must not run under sudo), then replace
# the binary with `sudo install`. The copy keeps the binary's file name:
# codesign takes the identifier from it, and TCC checks the identifier.
sign_binary_with_sudo() {
    local binary="$1"
    local hash="$2"
    # `-r /dev/tty` only checks the file mode; opening it shows whether this
    # process really has a terminal for the sudo prompt.
    if ! { : </dev/tty; } 2>/dev/null; then
        echo "ERROR: $(dirname "$binary") is not writable and no terminal is"
        echo "       available for a sudo prompt. Re-run from a terminal."
        exit 1
    fi
    TMPDIR_SIGN="$(mktemp -d)"
    local copy
    copy="$TMPDIR_SIGN/$(basename "$binary")"
    cp "$binary" "$copy"
    if ! codesign -s "$hash" -f "$copy" 2>&1; then
        echo "ERROR: codesign failed for $copy."
        exit 1
    fi
    echo "==> $(dirname "$binary") is not writable: sudo is needed to replace the binary."
    if ! sudo install -m 755 "$copy" "$binary"; then
        echo "ERROR: could not replace $binary with the signed copy."
        exit 1
    fi
    echo "==> Signed: $binary"
}

# ----- main flow ----------------------------------------------------------

# Reset mode (ST_RESET=1) nukes existing certs so a stuck install — e.g.
# a cert created without a partition list that triggers a runtime
# "codesign wants to access key" popup — can recover cleanly.
if [ "${ST_RESET:-0}" = "1" ]; then
    echo "==> Reset requested: purging all '$CERT_NAME' certs and identities..."
    purge_all_certs
fi

identity_count=$(count_identities)

if [ "$identity_count" = "1" ]; then
    echo "Code-signing identity \"$CERT_NAME\" already present."
    if [ -n "$BINARY" ]; then
        sign_binary "$BINARY"
    fi
    exit 0
fi

if [ "$identity_count" -gt 1 ]; then
    echo "==> Found $identity_count duplicate '$CERT_NAME' identities;" \
         "recreating cleanly..."
fi

# Either no identity, or duplicates — full purge before fresh creation.
purge_all_certs

if [ -z "$KEYCHAIN_PASS" ]; then
    # Read from /dev/tty so `-s` (no-echo) works even when stdin was
    # inherited from a parent process (e.g. `screen-transit --init`).
    if [ -r /dev/tty ]; then
        read -s -p "Login keychain password (for code-signing setup): " \
            KEYCHAIN_PASS < /dev/tty
        echo
    else
        echo "ERROR: No terminal available for password prompt."
        echo "       Run manually: screen-transit-signing.sh"
        exit 1
    fi
fi

TMPDIR_CERT="$(mktemp -d)"

echo "==> Creating self-signed code-signing certificate..."

# `req -addext` marks the cert for code signing (keyUsage/extendedKeyUsage).
# The LibreSSL shipped with older macOS may lack it — fail with an actionable
# message rather than emit a cert codesign can't use. (Captured to a variable
# and matched with a here-string: piping `openssl ... | grep -q` gives a false
# negative under `set -o pipefail` because grep closes the pipe early.)
openssl_req_help="$(/usr/bin/openssl req -help 2>&1 || true)"
if ! grep -q -- '-addext' <<<"$openssl_req_help"; then
    echo "ERROR: /usr/bin/openssl ($(/usr/bin/openssl version)) lacks 'req -addext'," >&2
    echo "       which screen-transit needs to mark the certificate for code signing." >&2
    echo "       Install a newer OpenSSL/LibreSSL (e.g. 'brew install openssl') and retry." >&2
    exit 1
fi

# Capture openssl stderr so a failure under `set -euo pipefail` carries a
# diagnostic instead of aborting the script silently.
if ! openssl_err=$(/usr/bin/openssl req -x509 -newkey rsa:2048 \
    -keyout "$TMPDIR_CERT/key.pem" \
    -out "$TMPDIR_CERT/cert.pem" \
    -days 3650 -nodes \
    -subj "/CN=$CERT_NAME" \
    -addext "keyUsage=digitalSignature" \
    -addext "extendedKeyUsage=codeSigning" 2>&1); then
    echo "ERROR: openssl req failed to create the certificate:" >&2
    echo "$openssl_err" >&2
    exit 1
fi

if ! openssl_err=$(/usr/bin/openssl pkcs12 -export \
    -out "$TMPDIR_CERT/cert.p12" \
    -inkey "$TMPDIR_CERT/key.pem" \
    -in "$TMPDIR_CERT/cert.pem" \
    -passout pass:screen-transit-tmp 2>&1); then
    echo "ERROR: openssl pkcs12 export failed:" >&2
    echo "$openssl_err" >&2
    exit 1
fi

# Unlock the login keychain. The password is fed to `security` on stdin
# (command mode, `-i`) so it never appears in argv / `ps` output. A wrong
# password aborts loudly here instead of being swallowed and later reported
# as "Setup complete".
if ! security -i <<EOF
unlock-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
EOF
then
    echo "ERROR: keychain password incorrect — could not unlock the login keychain." >&2
    echo "       Re-run and enter your macOS login password when prompted." >&2
    exit 1
fi

# Two separate access mechanisms control whether codesign can use the key:
#   1. The ACL (`-A` = "any app, no warning") — short-circuits the key ACL.
#   2. The partition list (set-key-partition-list) — required since macOS
#      Sierra for any app to use the key without an interactive prompt.
# Both are set so that fresh installs work, AND so that users with stale
# keychain state (orphan keys from prior runs) don't hit a runtime
# "codesign wants to access key" popup.
# The partition-list password is likewise supplied on stdin (command mode);
# only `add-trusted-cert` would trigger a GUI dialog, which we deliberately
# skip (trust isn't needed — TCC keys permissions to the signing identity
# hash regardless of trust).
security import "$TMPDIR_CERT/cert.p12" \
    -k "$KEYCHAIN" \
    -P screen-transit-tmp \
    -A

# A failure here means the partition list wasn't set and codesign would prompt
# at runtime, so abort loudly rather than silently swallowing it.
if ! security -i <<EOF
set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASS" -c "$CERT_NAME" "$KEYCHAIN"
EOF
then
    echo "ERROR: set-key-partition-list failed — the signing key's partition list" >&2
    echo "       was not set, so codesign would prompt at runtime. Aborting." >&2
    exit 1
fi

if ! security find-certificate -c "$CERT_NAME" >/dev/null 2>&1; then
    echo "ERROR: Certificate was imported but not found."
    exit 1
fi

echo "==> Certificate \"$CERT_NAME\" created and ready for code signing."

if [ -n "$BINARY" ]; then
    sign_binary "$BINARY"
fi
