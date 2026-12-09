---
title: "Before diagnosing an old event from logs: daily log files are deleted after 7 days"
refs: [sources/screen-transit-core/Logger.swift#FileLogSink]
---

The daemon writes to stderr and to one log file per day, `~/Library/Logs/screen-transit/YYYY-MM-DD.log`, and deletes files older than 7 days (`FileLogSink.maxLogAgeDays`). The purge runs whenever the sink opens a new day's file: on the first log line after start and at each date change. An event older than a week is gone from the logs. (the 2026-07-15 remediation plan; the code review of the same day)
