---
title: --doctor and the README miss the sh.brew.screen-transit service label
status: done
type: bug
priority: 2
created: 2026-12-09T14:47:54Z
closed: 2026-12-09T14:59:03Z
reason: --doctor accepts sh.brew.screen-transit and homebrew.mxcl.screen-transit; DoctorServiceTests cover both labels for OK and conflict; README, deploy.sh comment and Note one-install-only name both labels
---

Homebrew 7 (seen with 7.0.20 on 2026-12-09) loads the service under the launchd label `sh.brew.screen-transit`, from `~/Library/LaunchAgents/sh.brew.screen-transit.plist`. screen-transit only knows the older label `homebrew.mxcl.screen-transit`:

- `sources/screen-transit-core/DoctorService.swift:9` (`brewServiceLabel`): with the service running, `--doctor` warns "No screen-transit launchd service is loaded". It would also miss a conflict where this service and the deploy.sh service `com.screen-transit.agent` are both loaded.
- `README.md:169-172`: the `launchctl kickstart -k gui/$(id -u)/homebrew.mxcl.screen-transit` restart command fails on such an install (`brew services restart screen-transit` still works).
- `deploy.sh:18` (comment) and the Note `one-install-only` name only the old label.

Older Homebrew versions still use `homebrew.mxcl.screen-transit`, so both labels must be accepted.

## Why

`--doctor` exists to find install conflicts (Note `one-install-only`); with the new label it reports a running service as missing and cannot see two services racing on Bluetooth events.

## Acceptance

- `--doctor` reports the Homebrew service as loaded under either label, `sh.brew.screen-transit` or `homebrew.mxcl.screen-transit`
- `--doctor` reports a conflict and exits 1 when the deploy.sh service and a Homebrew service under either label are both loaded
- A test covers both labels
- README, the deploy.sh comment and the Note `one-install-only` name both labels; the README kickstart command works for either
