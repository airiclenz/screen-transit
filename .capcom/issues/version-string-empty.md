---
title: "--version prints no version: the build system eats the plugin's $(...)"
status: done
type: bug
priority: 1
created: 2026-12-09T13:39:01Z
closed: 2026-12-09T13:40:27Z
reason: Plugin script reads VERSION with read instead of command substitution, so no dollar-paren reaches the build system; debug and release --version print 0.5.1
---

Since v0.5.1, `screen-transit --version` prints `screen-transit ` with no number; `--help` and the daemon start log line show an empty version too. The `GenerateVersion` build-tool plugin (`plugins/generate-version/plugin.swift`) runs `/bin/sh -c` with a script that reads `VERSION` through `$(tr -d ...)`. The current Swift build system (Xcode 27 toolchain, `swift build`) expands `$(NAME)` in build-command arguments as its own build setting, so the shell receives `""` and the generated `Version.swift` holds `let appVersion = ""`. `swift build -v` shows the expanded command. Running the same script by hand prints `0.5.1`. Found after installing v0.5.1 with Homebrew on 2026-12-09.

## Why

Users cannot tell which version runs, and `--doctor` and bug reports lose the version. Screen switching is not affected.

## Acceptance

- A fresh `swift build` and `swift build -c release` produce a binary whose `--version` prints `screen-transit <VERSION>`
- The generated script has no `$(` sequence the build system can expand
- VERSION stays the only version source (Note `version-single-source`)
