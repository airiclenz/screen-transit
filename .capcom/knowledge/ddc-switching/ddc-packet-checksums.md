---
title: "Before editing DDC/CI frames or adding a VCP code: each frame has its own checksum seed"
refs: [sources/screen-transit-core/DDCPacket.swift, tests/screen-transit-core-tests/DDCPacketTests.swift]
---

All wire math is in the pure, IOKit-free `DDCPacket` enum; `DDCService` only does the dlsym and I2C calls. The checksum seeds differ per frame and are easy to "fix" wrongly. The Set-VCP write checksum starts at 0x6E and includes the host source address 0x51. The Get-VCP read-request checksum starts at 0x6E and leaves 0x51 out (m1ddc and the spec agree). The reply checksum starts at 0x50 over the first 10 bytes. One wrong byte and every monitor ignores the command without any error. A read waits 50 ms (the spec minimum is 40 ms), then reads 11 bytes at chip 0x37, sub-address 0x50. `DDCPacketTests` pins the exact bytes, so change code and tests together. (the 2026-07-15 remediation plan; the code review of the same day; screen-transit.TDD.md "DDCService.swift")
