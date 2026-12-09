---
title: "Before changing how the daemon reacts to a bad config: it stays up idle, never exits"
refs: [sources/screen-transit/main.swift, launchd/com.screen-transit.agent.plist, sources/screen-transit-core/Config.swift]
---

When the config cannot be loaded, the daemon logs the loader's error and `config invalid — running idle; fix <path> and restart the agent`, then runs with zero rules (`ScreenTransitConfig.empty`). It must not `exit(1)`: both installs keep the daemon alive (the deploy.sh plist has `KeepAlive=true`, the Homebrew service has `keep_alive true`), so an exit becomes a respawn loop that floods the log. There is no file watcher: a fixed config takes effect on the next restart (`launchctl kickstart -k ...` or `brew services restart`). The subcommands (`--test`, `--list-displays`, `--init`, `--doctor`, `--write-default-config`) exit before the config is read, so a bad config does not affect them. They keep their own exit codes: `--test`, `--init`, `--doctor` and `--write-default-config` exit 1 on failure; `--list-displays` always exits 0. (the 2026-07-15 remediation plan; the code review of the same day; screen-transit.TDD.md "launchd")
