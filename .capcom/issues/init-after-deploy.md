---
title: "--init fails after a deploy.sh install: signing script not next to the binary"
status: done
type: bug
priority: 1
created: 2026-12-09T09:02:35Z
closed: 2026-12-09T10:30:02Z
reason: "deploy.sh installs the signing script, uninstall.sh removes it; signing script signs a copy and uses sudo install when the folder is not writable. Verified in a scratch harness by two independent verifiers, and by hand: deploy.sh, --init --reset, codesign -dv, agent restart, uninstall.sh all passed."
---

`screen-transit --init` (and `--init --reset`) looks for `screen-transit-signing.sh` next to the running binary (sources/screen-transit-core/InitService.swift). deploy.sh installs the binary to `/usr/local/bin` but runs the signing script from the repo checkout and never copies it there. So on a deploy.sh install, `--init` fails with "Signing script not found next to binary", and the user has no recovery path for a broken signing cert.

## Why

`--init --reset` is the documented fix for the "codesign wants to access key" popup; it must work for both install kinds.

## Acceptance

- After ./deploy.sh, `/usr/local/bin/screen-transit --init --reset` finds the signing script and re-signs the binary
- uninstall.sh removes whatever deploy.sh added

## Log

- 2026-12-09 Airic Lenz: Fix in working tree (uncommitted): deploy.sh installs the signing script, uninstall.sh removes it, signing script signs a copy + sudo install when the folder is not writable, --init Next steps show both installs, README/Note/CHANGELOG updated. Verified in a scratch harness with fake codesign/sudo; real deploy + --init --reset still to be checked by hand.
