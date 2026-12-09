---
title: "Before editing scripts/release.sh: it stays Bash 3.2"
refs: [scripts/release.sh, scripts/release_test.sh, .github/workflows/ci.yml, docs/adr/0002-release-pipeline.md]
---

`scripts/release.sh` is Bash, not a Swift or Go tool, because the package must stay a plain `swift build` for the Homebrew formula: a release-tool target would be built on every user's install. Write it for the Bash 3.2 that ships with macOS: no associative arrays, no `mapfile`. CI runs `scripts/release_test.sh` with `/bin/bash` on macOS and shellcheck (`--severity=warning`) on release.sh, release_test.sh and `.github/scripts/version-bump.sh`; add a test case there for any change. (Learned 2026-12-09, source: docs/adr/0002-release-pipeline.md.)
