# Input Switches stay confined to the main queue

The Switch Orchestrator schedules every Input Switch through a Delay Scheduler
whose production adapter (`MainQueueDelayScheduler`) runs the work on the main
dispatch queue, and it mutates its `pendingWork` debounce map only from that
queue. We keep this single-queue confinement deliberately: it is what makes the
orchestrator, the `pendingWork` map, and the global `Log` sink race-free without
any locking, which in turn is what lets the Reconnection Storm behaviour be
tested deterministically with a manual scheduler.

## Consequences

- Accepted cost: each Input Switch blocks the main queue for the DDC/CI I/O it
  performs (~100 ms per switch; several simultaneous rules serialise, and an I2C
  stall against an unresponsive display stalls all event processing). This is the
  Medium finding in `docs/reviews/code-review-2026-07-15.md` and is accepted, not
  a bug.
- Moving Input Switches off the main queue later is a deliberate change, never a
  drive-by: it requires a new `DelayScheduler` adapter **plus** making
  `pendingWork` and the `Log` sink thread-safe. The Delay Scheduler seam exists so
  that when the trade-off is revisited it is a one-adapter change (with the
  accompanying thread-safety work), not a rewrite.
