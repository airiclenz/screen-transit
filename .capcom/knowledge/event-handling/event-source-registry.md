---
title: "Before adding an Event Source type: register it in EventSourceType.all and wire it in main.swift"
refs: [sources/screen-transit-core/EventSource.swift#EventSourceType, sources/screen-transit-core/Config.swift, sources/screen-transit/main.swift]
---

Valid `source:` values in the config come from `EventSourceType.all` (today only `bluetooth`, also the default when `source:` is left out). A new Event Source type must be added there, or every rule that uses it fails the config load as "unknown source". It must also be created and passed to `orchestrator.addEventSource` in main.swift, which today wires only `BluetoothEventSource`. (the 2026-07-15 remediation plan)
