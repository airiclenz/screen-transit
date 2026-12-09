---
title: "Before editing the default config or deploy.sh: InitService holds the only template; --write-default-config is hidden on purpose"
refs: [sources/screen-transit-core/InitService.swift#writeDefaultConfigIfMissing, sources/screen-transit/main.swift, deploy.sh]
---

The default config template exists once in the repo: `InitService.defaultConfigYAML`. Its "Reload after editing" comment lists both installs (`brew services restart screen-transit` and `launchctl kickstart -k gui/$(id -u)/com.screen-transit.agent`). `--init` writes it for Homebrew users. `deploy.sh` does not keep its own copy: it runs the freshly built binary with `--write-default-config`, which writes the template only when no config exists and prints the path. That flag is install tooling, so it is left out of `--help` and the README usage on purpose; do not "fix" that, and do not add a second template copy to deploy.sh. Change the template only in `InitService`. (the 2026-07-15 remediation plan; screen-transit.TDD.md "InitService.swift"; commit 25d3c10)
