---
title: "Before logging external input or adding a log sink: Log escapes control characters; never bypass it"
refs: [sources/screen-transit-core/Logger.swift, sources/screen-transit-core/BluetoothEventSource.swift]
---

Every log line goes through `Log.sink`. Bluetooth device names come from any nearby radio (up to about 248 bytes) and end up in log files that users `tail -f`. Before any sink sees a message, `Log` turns every control character (below 0x20, and 0x7F) into a visible `\xHH`, in one place, so newlines and ANSI escapes cannot fake a log line or drive the terminal. `BluetoothEventSource` also cuts logged names to 64 characters (in the debug "connect detail" line). New `Log` calls get the escaping for free; do not write raw external strings to stderr or a file around `Log`. (the 2026-07-15 remediation plan; the code review of the same day; screen-transit.TDD.md "Logger.swift")
