---
title: "Before reasoning about two queued switches or changing the debounce: it is keyed per target, not per rule"
refs: [sources/screen-transit-core/SwitchOrchestrator.swift#scheduleSwitch, sources/screen-transit-core/Config.swift]
---

The Switch Orchestrator keys pending switches in `pendingWork` by target, `"source|deviceIdentifier|display"`, not by rule name. A new matching event for the same target inside the Delay Window cancels the pending switch and schedules its own. So a connect Rule and a disconnect Rule for the same device and display (they have different names) collapse to the newer one: a Reconnection Storm ends in one Input Switch. Different displays never cancel each other. Keying by rule name would never collapse a connect/disconnect pair. Rule names must still be unique: the config loader rejects duplicates. Duplicates are rejected because a Rule is known by its name in every log line. (the 2026-07-15 remediation plan; the code review of the same day; screen-transit.TDD.md "Reconnection storms"; commit bf0583d)
