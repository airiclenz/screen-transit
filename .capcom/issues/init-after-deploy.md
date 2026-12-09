---
title: "--init fails after a deploy.sh install: signing script not next to the binary"
status: open
type: bug
priority: 1
created: 2026-12-09T09:02:35Z
---

`screen-transit --init` (and `--init --reset`) looks for `screen-transit-signing.sh` next to the running binary (sources/screen-transit-core/InitService.swift). deploy.sh installs the binary to `/usr/local/bin` but runs the signing script from the repo checkout and never copies it there. So on a deploy.sh install, `--init` fails with "Signing script not found next to binary", and the user has no recovery path for a broken signing cert.

## Why

`--init --reset` is the documented fix for the "codesign wants to access key" popup; it must work for both install kinds.

## Acceptance

- After ./deploy.sh, `/usr/local/bin/screen-transit --init --reset` finds the signing script and re-signs the binary
- uninstall.sh removes whatever deploy.sh added
