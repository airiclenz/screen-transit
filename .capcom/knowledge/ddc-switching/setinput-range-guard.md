---
title: "Before adding a caller of DDCService.setInput: validate input 0–255 first, the UInt16 conversion traps"
refs: [sources/screen-transit-core/DDCService.swift#setInput, sources/screen-transit-core/CLIArguments.swift#parseTest, sources/screen-transit-core/Config.swift]
---

`DDCService.setInput` turns the input code into `UInt16(inputCode)`, which crashes the process on a negative value. Every caller must check the range first. Today there are two paths: `--test` goes through `CLIArguments.parseTest` (display >= 1, input in `CLIArguments.inputRange`, 0...255), and config rules go through `ConfigLoader` (input 0–255). A new entry point to `setInput` needs the same check. (the 2026-07-15 remediation plan; the code review of the same day)
