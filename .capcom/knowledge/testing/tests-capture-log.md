---
title: "Before adding a test file: subclass CoreTestCase so tests never write real log files"
refs: [tests/screen-transit-core-tests/support/CoreTestCase.swift, tests/screen-transit-core-tests/support/CaptureLogSink.swift, sources/screen-transit-core/Logger.swift]
---

`Log` is a global static; its default sink writes to stderr and to real files in `~/Library/Logs/screen-transit/`. A new test class subclasses `CoreTestCase` (tests/screen-transit-core-tests/support/), which installs a fresh `CaptureLogSink` before each test and restores the previous sink after. Then `swift test` writes nothing into the developer's home, and tests can assert on `logSink.messages`. Only a suite whose code never logs may use plain `XCTestCase` (today: DDCPacketTests). (the 2026-07-15 remediation plan; screen-transit.TDD.md "Logger.swift")
