---
title: "Before running swift test locally: Command Line Tools lack XCTest, point DEVELOPER_DIR at Xcode"
refs: [.github/workflows/ci.yml, Package.swift]
---

The test suite needs XCTest, which ships with Xcode, not with the Command Line Tools. When `xcode-select -p` prints /Library/Developer/CommandLineTools, `swift test` fails with "no such module XCTest". Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` instead. Do not run `sudo xcode-select --switch`: it changes the toolchain for the whole machine. CI runs on `macos-latest`, which has Xcode, so it runs plain `swift test` (.github/workflows/ci.yml). (the 2026-07-15 remediation plan)
