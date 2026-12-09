---
title: Read the input back after a switch and report the real outcome
status: open
type: feature
priority: 3
created: 2026-12-09T09:02:35Z
---

"Input switch successful" only means the I2C write was acked on the bus (see Note ddc-success-meaning). After writing VCP 0x60, read it back with DDCPacket.parseVCPReply; on a mismatch log "switch attempted; monitor did not confirm".

## Acceptance

- A switch the monitor ignored is logged as not confirmed
