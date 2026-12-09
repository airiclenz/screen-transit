---
title: "Before changing the config loader, daemon start-up or logging: read the child Notes"
refs: [sources/screen-transit-core/Config.swift, sources/screen-transit-core/Logger.swift, sources/screen-transit/main.swift]
---

The child Notes hold the rules for loading the config, starting the daemon and writing logs: `config-parser`, `daemon-bad-config-idle`, `default-config-template`, `log-sanitizing`, `log-retention`. List them with `capcom know tree config-and-logs`.
