---
title: "Before changing how displays are found or switched over DDC/CI: read the child Notes"
refs: [sources/screen-transit-core/DDCService.swift, sources/screen-transit-core/DDCPacket.swift]
---

The child Notes hold the traps in display enumeration and DDC/CI switching: `ddc-private-api`, `display-numbering`, `ddc-packet-checksums`, `ddc-write-twice`, `ddc-input-low-byte`, `ddc-success-meaning`, `setinput-range-guard`. List them with `capcom know tree ddc-switching`.
