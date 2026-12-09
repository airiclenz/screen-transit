---
title: "Before running or changing release.sh against old tags: tags up to v0.5.0 are lightweight"
refs: [scripts/release.sh#probe_tag, scripts/release.sh#verify_tag, scripts/release.sh#cmd_status]
---

Every tag up to and including v0.5.0 is a lightweight tag. From the next release on, each release tag must be annotated (the CI tagger makes it). `release.sh` checks this: `probe_tag` reports a lightweight tag as `unknown`, and `verify_tag` in `publish` refuses it. Plain `release.sh status` probes the VERSION in the checkout only when it is above the latest published release, so the old tags are never judged. But a version you pass on the command line is always probed: `status v0.5.0` will show the tag step as `unknown`, and that is expected. (Learned 2026-12-09, source: docs/adr/0002-release-pipeline.md.)
