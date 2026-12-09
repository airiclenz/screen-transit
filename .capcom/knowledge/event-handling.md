---
title: "Before changing Bluetooth events or switch scheduling: read the child Notes"
refs: [sources/screen-transit-core/BluetoothEventSource.swift, sources/screen-transit-core/SwitchOrchestrator.swift]
---

The child Notes hold the traps in how device events are detected and how Input Switches are scheduled: `bluetooth-disconnect-polling`, `bluetooth-source-lifetime`, `event-source-registry`, `debounce-per-target`, `debounce-work-item`, `main-queue-confinement`. List them with `capcom know tree event-handling`.
