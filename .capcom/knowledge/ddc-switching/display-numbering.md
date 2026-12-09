---
title: "Before changing display enumeration: numbering matches m1ddc only by skipping non-External proxies"
refs: [sources/screen-transit-core/DDCService.swift#isExternalDisplay]
---

Display numbers match `m1ddc display list` only because `DDCService` skips every `DCPAVServiceProxy` whose `Location` is not "External". Without the filter, a docked MacBook's built-in panel ("Embedded") takes number 1 and shifts every external display by one. Read `Location` with `IORegistryEntrySearchCFProperty(..., kIORegistryIterateRecursively | kIORegistryIterateParents)`, as m1ddc does: it finds the property on the proxy or on any ancestor. The 2026-07-15 plan found it only on an ancestor; on macOS (Darwin 27.2), checked 2026-12-09, it is on the proxy itself (`ioreg -r -c DCPAVServiceProxy -l | grep Location` shows it). Keep the parent-search form, which covers both. If a display is unplugged and plugged back, its number can change. (the 2026-07-15 remediation plan; the code review of the same day)
