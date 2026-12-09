---
title: "Before changing who owns an event source or recreating it at runtime: stop() the old one first"
refs: [sources/screen-transit-core/BluetoothEventSource.swift#stop, sources/screen-transit-core/EventSource.swift, sources/screen-transit/main.swift]
---

`IOBluetoothUserNotification` keeps an unsafe, non-retaining reference to the object it calls. If the Bluetooth Event Source is freed while still registered, the next notification is a use-after-free crash, not a leak. Today `main.swift` holds the source in a top-level constant and the orchestrator's `eventSources` array holds it too. `stop()` (part of the `EventSource` protocol) invalidates the poll timer and unregisters the notification; it is safe to call twice, `deinit` calls it, and after it `pollTick()` emits nothing. A future config reload that replaces sources must call `stop()` on the old one. Any new event source that registers an OS callback needs the same `stop()`/`deinit` pairing. (the 2026-07-15 remediation plan; the code review of the same day; screen-transit.TDD.md "Lifetime invariant and teardown")
