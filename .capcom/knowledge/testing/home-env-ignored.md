---
title: "Before testing with a scratch HOME: screen-transit ignores $HOME and touches your real config and logs"
refs: [sources/screen-transit/main.swift, sources/screen-transit-core/InitService.swift, sources/screen-transit-core/Logger.swift, sources/screen-transit-core/DoctorService.swift]
---

Every config and log path is built from `FileManager.default.homeDirectoryForCurrentUser`, which on macOS reads the user database and ignores `$HOME`. So `HOME=<scratch> screen-transit ...` still reads and writes the real `~/.config/screen-transit/config.yaml` and `~/Library/Logs/screen-transit/`; `--write-default-config` or `--init` can then touch the real config. To isolate a manual run, back up the real file and restore it in a `trap`. `CFFIXED_USER_HOME=<scratch>` does move Foundation's home folder (checked 2026-12-09 through the same API); prefer it to `HOME` if you need a fake home. (the 2026-07-15 remediation plan)
