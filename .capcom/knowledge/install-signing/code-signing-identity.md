---
title: "Before changing signing or the install layout: signing exists only to keep the Bluetooth permission"
refs: [sources/screen-transit-core/InitService.swift#runSigningScript, screen-transit-signing.sh, deploy.sh]
---

macOS TCC remembers the Bluetooth permission by the signing identity, so the binary is signed only to keep that grant across upgrades. Each machine creates its own self-signed `Screen Transit Local` identity in the login keychain. This is on purpose, to avoid paying for the Apple Developer Program; the cost is one keychain password prompt. `--init` runs `screen-transit-signing.sh` from the same folder as the running binary, after resolving symlinks. The Homebrew formula installs the script into `bin` next to the binary, and its `post_install` re-signs on upgrade. `deploy.sh` signs during the deploy from the repo copy and does not install the script into `/usr/local/bin`, so `--init` on a deploy.sh install cannot find it. If you move the binary, move the script with it. (Learned 2026-05-26, source: screen-transit.TDD.md "Code signing", "InitService.swift"; deploy.sh gap found 2026-12-09.)
