---
title: "Before porting or after a macOS upgrade breaks switching: DDC/CI uses private IOAVService calls"
refs: [sources/screen-transit-core/DDCService.swift]
---

DDC/CI goes through the private `IOAVServiceCreate`, `IOAVServiceWriteI2C` and `IOAVServiceReadI2C`, found at runtime with `dlsym(RTLD_DEFAULT, …)` and applied to `DCPAVServiceProxy` services, the same way m1ddc does it. This works only on Apple Silicon. No entitlement and no code signing is needed for the I2C access (signing exists only for the Bluetooth permission). The TDD records these calls as stable on macOS 12–15; if Apple changes them, every DDC tool breaks the same way, and we follow the fix m1ddc ships. Monitors accept DDC/CI on every connected port, not only the active input; that is why a disconnect rule can switch the monitor away from this Mac. (Learned 2026-05-21/2026-05-26, source: screen-transit.TDD.md "DDCService.swift", "DDC/CI: Inactive Input Behaviour", "IOAVService stability".)
