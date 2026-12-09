---
title: CI checks that the built binary prints the VERSION file
status: done
type: task
priority: 2
deps: [version-string-empty]
created: 2026-12-09T13:39:01Z
closed: 2026-12-09T13:40:51Z
reason: ci.yml test job checks that the release binary's --version equals 'screen-transit' plus VERSION; passes locally, fails on a wrong VERSION
---

Nothing caught the empty version in v0.5.1: CI builds and tests but never runs the binary, and the release smoke test checks `--version` only on a machine that already has the Homebrew install. Add a CI step after the release build that runs `.build/release/screen-transit --version` and fails unless it prints `screen-transit` followed by the contents of `VERSION`.

## Why

A broken version string must fail CI, and so block the release gate, before it ships.

## Acceptance

- ci.yml fails when the built binary's `--version` output does not match `VERSION`
- The step passes on main once version-string-empty is fixed
