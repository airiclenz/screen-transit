---
title: "Before tidying the DDC write loop or adding sleeps: writes are sent twice on purpose"
refs: [sources/screen-transit-core/DDCService.swift#writeI2C]
---

`writeI2C` calls `IOAVServiceWriteI2C` twice, with a 10 ms `usleep` before each call, and stops early on an IO error. This copies m1ddc's DDC_ITERATIONS / DDC_WAIT pattern: some monitors (the Dell U3423WE we tested) report a successful single write but never switch. Do not remove the loop as redundant. If a monitor still drops writes, raise the iteration count or the wait inside `writeI2C`; do not add a sleep around `setInput`. The VCP read request also goes through `writeI2C`, so it is sent twice as well. (Learned 2026-05-26, source: screen-transit.TDD.md "DDCService.swift", "Single-write monitor drops"; the code review of the same day)
