---
title: "Add --dry-run: log what would happen without DDC writes"
status: open
type: feature
priority: 3
created: 2026-12-09T09:02:35Z
---

A `--dry-run` flag that runs the daemon normally but logs each Input Switch instead of sending it.

## Acceptance

- With --dry-run, events are logged as would-switch and no DDC/CI write is sent
