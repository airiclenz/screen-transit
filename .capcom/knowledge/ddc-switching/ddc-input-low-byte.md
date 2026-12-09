---
title: "Before changing the \"already on this input\" check: compare only the low byte of VCP 0x60"
refs: [sources/screen-transit-core/DDCPacket.swift#matchesLowByte, sources/screen-transit-core/DDCService.swift#setInput]
---

VCP 0x60 (input source) is documented as 16-bit, but some monitors (the Dell U3423WE) copy the low byte into the high byte, so input 15 reads back as 0x0F0F and the full value never equals the input code. `setInput` therefore skips the write only when `current & 0xFF` equals the requested code (`DDCPacket.matchesLowByte`). Any future code that reads the input back must use the same low-byte rule, never the raw 16-bit value. `DDCPacketTests` pins this with 0x0F0F vs input 15. (Learned 2026-05-26, source: screen-transit.TDD.md "Reply parsing for setInput early-return"; the code review of the same day)
