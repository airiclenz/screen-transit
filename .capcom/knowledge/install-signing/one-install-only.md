---
title: "Before changing install scripts or triaging double switches: never run the Homebrew and deploy.sh installs together"
refs: [deploy.sh, sources/screen-transit-core/DoctorService.swift]
---

The Homebrew install runs under the launchd label `sh.brew.screen-transit` (Homebrew 7 and later) or `homebrew.mxcl.screen-transit` (older Homebrew), the deploy.sh install under `com.screen-transit.agent`. Both can be loaded at once, and then two daemons react to every Bluetooth event and race each other. `deploy.sh` refuses to run when Homebrew has the formula installed. `screen-transit --doctor` only reads (files, `launchctl list`, each binary's `--version`), reports when both services are loaded (it accepts either Homebrew label), and exits 1. To switch installs, uninstall one first. (Learned 2026-05-26, source: screen-transit.TDD.md "launchd", "DoctorService.swift".)
