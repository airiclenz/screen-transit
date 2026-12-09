---
title: "Signing script: the keychain password prompt checks /dev/tty with -r, which passes without a terminal"
status: open
type: bug
priority: 3
created: 2026-12-09T09:55:51Z
---

When a new certificate is created and `ST_KEYCHAIN_PASS` is empty, screen-transit-signing.sh prompts for the keychain password from `/dev/tty`. The guard before it is `[ -r /dev/tty ]` (around line 136). `-r` only checks the file mode (`crw-rw-rw-`), so it is true even when the process has no controlling terminal. Then `read ... </dev/tty` fails ("Device not configured"), and `set -e` stops the script without the clear "No terminal available for password prompt" message. Found during init-after-deploy; `sign_binary_with_sudo` in the same script already opens the device instead: `{ : </dev/tty; } 2>/dev/null`.

## Why

Without a terminal (for example the Homebrew `post_install` sandbox, or an agent), the user gets a silent failure instead of the message that tells them to run the script manually.

## Acceptance

- With no controlling terminal and no identity, the script prints "No terminal available for password prompt" and exits 1
- With a terminal, the password prompt works as before
