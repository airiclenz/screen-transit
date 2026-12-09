---
title: "Before moving work off the main queue: switches and debounce state are main-queue-only by design"
refs: [sources/screen-transit-core/DelayScheduler.swift#MainQueueDelayScheduler, sources/screen-transit-core/SwitchOrchestrator.swift, sources/screen-transit-core/Logger.swift, docs/adr/0001-main-queue-confinement.md]
---

Every Input Switch runs on the main queue (`MainQueueDelayScheduler` uses `DispatchQueue.main.asyncAfter`; Bluetooth callbacks and the poll Timer run on the main run loop). The `pendingWork` map and the global `Log.sink` are touched only from there. That is why they need no locks. The cost is accepted: each switch blocks the main queue for its DDC I/O (about 100 ms: two writes with 10 ms pauses plus a 50 ms wait before the read-back), and an I2C stall stops all event handling until it ends. Do not "fix" this in passing. Moving switches off the main queue needs a new `DelayScheduler` adapter and also a thread-safe `pendingWork` and `Log` sink. Reasons in ADR 0001. (2026-07-15, docs/adr/0001-main-queue-confinement.md; the 2026-07-15 remediation plan)
