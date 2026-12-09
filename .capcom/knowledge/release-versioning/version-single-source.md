---
title: "Before touching versioning, Package.swift or build scripts: VERSION is the only version source"
refs: [VERSION, plugins/generate-version/plugin.swift, Package.swift]
---

The top-level `VERSION` file holds a bare `X.Y.Z` and is the only place the version is written. The `GenerateVersion` build-tool plugin (plugins/generate-version/) turns it into `Version.swift` (`let appVersion = "X.Y.Z"`) inside the plugin work directory at every build, so a plain `swift build` from a fresh clone (which the Homebrew formula runs) gets the right version and nothing is written into the source tree. Do not commit a `Version.swift` (it would declare `appVersion` twice), and build.sh/deploy.sh must not write one. The release tag is `v` + VERSION, set by the tag-on-version-bump workflow. (the 2026-07-15 remediation plan; screen-transit.TDD.md "Project Structure")
