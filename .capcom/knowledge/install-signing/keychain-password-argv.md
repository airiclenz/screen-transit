---
title: "Before adding a security call or touching signing/install scripts: the keychain password never goes in argv"
refs: [screen-transit-signing.sh, deploy.sh, sources/screen-transit-core/InitService.swift#runSigningScript]
---

The keychain password is usually the user's macOS login password, and any local user can read argv with `ps -axo user,args`. So it never goes on a command line. screen-transit-signing.sh feeds `unlock-keychain` and `set-key-partition-list` to `security -i <<EOF` (stdin command mode, which still returns a non-zero exit status when its command fails) and aborts with an error on failure; never add `|| true` there, or a wrong password ends as "Setup complete". deploy.sh sets `ST_KEYCHAIN_PASS` only as a prefix on the one signing call (not `export`ed, so sudo, swift build and plugins do not inherit it) and unsets `KEYCHAIN_PASS` right after. `--init` puts it only in the environment of the signing-script process. (the 2026-07-15 remediation plan; the code review of the same day; screen-transit.TDD.md "Code signing"; commit 398673b)
