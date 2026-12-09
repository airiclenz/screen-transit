---
title: "With every user-visible change: add a bullet under ## [Unreleased] in CHANGELOG.md in the same commit"
refs: [scripts/release.sh#rollup_changelog, CHANGELOG.md]
---

A change a user would notice adds a `- ` bullet under `## [Unreleased]` in `CHANGELOG.md` in the same commit. `release.sh prepare` refuses to cut a release, and writes nothing, when there is no bullet under that heading (also when the heading is missing or the version already has a heading). (Learned 2026-12-09, source: docs/adr/0002-release-pipeline.md.)
