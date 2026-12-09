---
title: "Before calling a DDCService or Bluetooth adapter change done: swift test does not cover it, run the hardware checks"
refs: [sources/screen-transit-core/DDCService.swift, sources/screen-transit-core/BluetoothEventSource.swift]
---

Some code has no unit tests and can only be checked on real hardware: display enumeration (the External filter), the DDC I2C read/write sequence, and real Bluetooth connect/disconnect (`IOBluetoothConnectionStateReader` and `BluetoothEventSource.start()`). A green `swift test` does not prove a change there. Check by hand: (1) on a docked MacBook, `screen-transit --list-displays` numbering equals `m1ddc display list`; (2) `screen-transit --debug --test <display> <input>` run twice logs a valid reply and then "already on input …, skipping"; (3) switching the keyboard's channel away and back within the Delay Window gives one net Input Switch. (the 2026-07-15 remediation plan)
