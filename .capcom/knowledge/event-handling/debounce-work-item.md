---
title: "Before rewriting the debounce work item: a DispatchWorkItem cannot safely reference itself"
refs: [sources/screen-transit-core/SwitchOrchestrator.swift#WorkItemBox]
---

A `DispatchWorkItem` closure cannot safely refer to its own item: a `let` is not visible inside its own initializer, `[weak work]` captures nil, and a `var work: DispatchWorkItem!` box captured in the closure forms a cycle that leaks one item per event in this forever-running process. The orchestrator uses a private `WorkItemBox` with a weak `item`, set after the item is created, and removes `pendingWork[key]` only if it is still `=== box.item`. Do not add an `isCancelled` check inside the closure: on the serial main queue GCD never starts an item that was cancelled before it ran, so the check is dead code. (the 2026-07-15 remediation plan; the code review of the same day)
