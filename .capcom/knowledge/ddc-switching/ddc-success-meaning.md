---
title: "When the log says \"Input switch successful\" but the screen did not switch: success is only an I2C ack"
refs: [sources/screen-transit-core/DDCService.swift#setInput, sources/screen-transit-core/DDCPacket.swift#parseVCPReply, sources/screen-transit-core/SwitchOrchestrator.swift]
---

`setInput` returns true when both `IOAVServiceWriteI2C` calls finished with `kIOReturnSuccess` on the bus, or when the read showed the display already on that input. It does not read the input back after writing. So the daemon's "Input switch successful" line and `--test`'s "Success." do not prove the monitor acted. To tell our code from the hardware, run `m1ddc set input <code>` on the same display: if m1ddc works and we do not, the bug is in our DDC code. A verified-switch check, if added, must decode the reply with `DDCPacket.parseVCPReply` (the only reply decoder) and compare the low byte (see `ddc-input-low-byte`). (Learned 2026-05-26, source: screen-transit.TDD.md "False-positive setInput success"; the 2026-07-15 remediation plan)
