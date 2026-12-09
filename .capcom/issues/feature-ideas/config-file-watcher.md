---
title: Reload the config when the file changes
status: open
type: feature
priority: 3
created: 2026-12-09T09:02:35Z
---

Today the agent must be restarted after a config edit. Watch the config file (e.g. DispatchSource.makeFileSystemObjectSource) and reload it on change.

## Acceptance

- Editing config.yaml takes effect without restarting the agent
