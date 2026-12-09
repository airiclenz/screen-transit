---
title: "Before changing how Bluetooth disconnects are detected: they are polled on purpose"
refs: [sources/screen-transit-core/BluetoothEventSource.swift#pollTick, sources/screen-transit/main.swift]
---

Disconnects are found by a 1 s Timer that calls `isConnected()` for every MAC used by a `trigger: disconnect` rule, and fires on a true → false change (`pollTick()`). Do not switch back to `register(forDisconnectNotification:)`: it does not fire when a multi-host keyboard such as the Logitech MX Keys S moves to another channel, even though the OS sees the link drop. The extra delay is at most 1 s and sits inside the default 1 s Delay Window. `handleConnect` sets a watched device back to "connected" in the poll baseline, so the next disconnect after a reconnect fires again. At start-up the baseline comes from `seedDisconnectBaseline()`, which runs after the connect registration and overwrites any earlier value. (Learned 2026-05-26, source: screen-transit.TDD.md "Why disconnects are polled".)
