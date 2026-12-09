---
title: "Homebrew formula and --doctor: also remove or report /usr/local/bin/screen-transit-signing.sh from a deploy.sh install"
status: open
type: task
priority: 3
created: 2026-12-09T09:55:51Z
---

Since init-after-deploy, deploy.sh also installs `screen-transit-signing.sh` into `/usr/local/bin` (uninstall.sh removes it). The Homebrew formula caveats (tap repo airiclenz/homebrew-tap, a separate repo) tell users switching from a deploy.sh install to run only `sudo rm -f /usr/local/bin/screen-transit`, and `--doctor` (sources/screen-transit-core/DoctorService.swift) checks only that binary. A user who switches to Homebrew without running uninstall.sh keeps a stray signing script in `/usr/local/bin`. Harmless, but it is leftover from the old install.

## Why

Switching installs should leave nothing of the old install behind (Note one-install-only).

## Acceptance

- The formula caveats name both /usr/local/bin/screen-transit and /usr/local/bin/screen-transit-signing.sh in the legacy cleanup command
- `screen-transit --doctor` reports a leftover /usr/local/bin/screen-transit-signing.sh as part of a deploy.sh install
