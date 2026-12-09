---
title: "Before editing screen-transit-signing.sh or answering a keychain popup report: security/codesign traps"
refs: [screen-transit-signing.sh]
---

- Two certs with the same name make `codesign -s <name>` and `security delete-certificate -c <name>` fail with "ambiguous". The script therefore signs by the identity's SHA-1 hash and deletes certs one by one by hash. More than one identity makes it purge and create a fresh one.
- `security find-identity` runs without `-v`: `-v` hides self-signed certs that have no trust setting, but codesign can use them.
- The key needs the partition list `apple-tool:,apple:,codesign:` (`set-key-partition-list`). Without it codesign asks "codesign wants to access key" on every `brew upgrade`. The fix for a user is `screen-transit --init --reset` (it sets `ST_RESET=1`, which purges the old cert first).

(Learned 2026-05-26, source: screen-transit.TDD.md "Code signing".)
