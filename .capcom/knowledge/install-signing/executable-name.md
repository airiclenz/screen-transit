---
title: "Before renaming Package.swift targets: the executable must stay named screen-transit"
refs: [Package.swift, launchd/com.screen-transit.agent.plist, deploy.sh, sources/screen-transit-core/DoctorService.swift]
---

The executable product must stay named `screen-transit`. The Homebrew formula in the tap runs `opt_bin/"screen-transit"`, the launchd agent runs `/usr/local/bin/screen-transit`, deploy.sh installs `.build/release/screen-transit`, and `--doctor` looks for both binary paths. Renaming the target breaks all of them. (the 2026-07-15 remediation plan)
