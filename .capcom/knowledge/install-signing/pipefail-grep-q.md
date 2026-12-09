---
title: "Before writing `cmd | grep -q` under pipefail: early exit gives a false negative"
refs: [screen-transit-signing.sh]
---

Under `set -o pipefail`, `producer | grep -q pattern` can fail even when the pattern is there: `grep -q` exits on the first match, the producer gets SIGPIPE, and the pipeline returns non-zero. This hit `openssl req -help 2>&1 | grep -q addext` in screen-transit-signing.sh. Capture the output first and test it with a here-string: `help="$(cmd 2>&1 || true)"; grep -q -- '-addext' <<<"$help"`. macOS's LibreSSL 3.3.6 supports `req -addext`; the script still checks for it so older macOS fails with a clear message. (the 2026-07-15 remediation plan)
