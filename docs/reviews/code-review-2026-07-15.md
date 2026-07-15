# Code Review — full repository — 2026-07-15

**Scope:** Entire repository at `main` (v0.4.7 + CONTEXT.md), ~2,100 lines: 10 Swift files, 4 shell scripts, launchd plist, docs.
**Mission:** Bluetooth-triggered monitor input switcher for macOS (Apple Silicon) — Bluetooth connect/disconnect events matched against YAML rules drive DDC/CI VCP 0x60 input switches via IOAVService, running as a launchd user agent.
**Files reviewed:** 16

## Executive Summary

The most important finding: **config validation is broken at its core** — a clear-before-return bug in `ConfigLoader.flushRule` makes every "reject invalid config" branch unreachable, so any rule typo (wrong trigger spelling, bad MAC, `display: 0`) is silently dropped while the daemon reports a successful start. Combined with three adjacent defects (two legal YAML shapes silently mis-parsed, unknown `source:` values accepted as inert rules, and `exit(1)`-on-error colliding with launchd `KeepAlive=true` in a crash loop), the whole config-failure posture needs one coherent fix, not four patches.

Beyond that: the reconnection-storm debounce documented in the TDD does not actually work for the connect/disconnect rule pairs the default config ships; display enumeration counts embedded panels, breaking the promised m1ddc display-number parity on docked MacBooks; a fresh `git clone && swift build` does not compile; and the signing script passes the login-keychain password through `ps`-visible command lines. The codebase is otherwise well-built: the DDC quirk handling is faithful to its documentation, the single-threaded design is race-free, and the repo's zero-test state is the main structural liability.

## Intent & Architecture Findings

### High — Reconnection-storm debounce never engages for connect/disconnect rule pairs `[Intent + Correctness]`

- **Where:** `Sources/screen-transit/SwitchOrchestrator.swift:76,98-101`
- **What:** The TDD promises "if the opposite event fires within the delay window, the pending switch is cancelled and only the newer rule runs" — but `pendingWork` is keyed by `rule.name`, and a connect rule and disconnect rule for the same device are different rules with different names. Nothing cancels; both DDC writes execute. Conversely, two rules that *share* a name (never validated unique) cancel each other, so one display silently never switches.
- **Why it matters:** The flap scenario is the documented headline edge case (multi-host keyboard channel switch, wake flap). Today the monitor visibly switches away and back on every flap.
- **Fix:** Key `pendingWork` by `(source, deviceIdentifier, display)` so opposite-trigger rules for the same device/display supersede each other, and reject duplicate rule names at config load.

### High — Display enumeration counts embedded panels, breaking m1ddc display-number parity `[Intent]`

- **Where:** `Sources/screen-transit/DDCService.swift:13,93`
- **What:** README and config docs promise "display number as reported by `m1ddc display list`", but `getDisplayCount()`/`getDisplayService(at:)` enumerate every `DCPAVServiceProxy` without filtering, while m1ddc filters on `Location == "External"`. Verified on this machine: `ioreg` shows one `Embedded` proxy with no external display attached, so `--list-displays` reports 1 display with zero externals connected.
- **Why it matters:** On a docked MacBook — the README's headline use case — every m1ddc display number is off by one and VCP writes go to the embedded panel's proxy.
- **Fix:** Read each service's `Location` property (`IORegistryEntrySearchCFProperty`) and skip non-`External` entries in both functions. Confirm on a MacBook with an external display attached.

### Medium — `exit(1)` on invalid config collides with `KeepAlive=true` in a permanent crash loop `[Intent]` — warrants revisiting screen-transit.TDD.md

- **Where:** `Sources/screen-transit/main.swift:95-97` + `launchd/com.screen-transit.agent.plist:14-15`
- **What:** An unloadable config makes the daemon `exit(1)`; launchd's unconditional `KeepAlive` respawns it every ~10 s forever, spamming stderr and the daily log until the user fixes the config.
- **Why it matters:** A config typo is the project's own most-realistic failure input; the current posture turns it into an infinite crash/relaunch loop. Note the interaction with the Critical finding below: making invalid rules fail the load (correct) makes this loop *more* reachable — the two must be fixed together.
- **Fix:** For daemon mode, treat unloadable config like the empty-rules case (log the descriptive error, run idle); keep `exit(1)` for interactive CLI invocations. Update the TDD to match.

### Medium — Unknown `source:` values silently accepted, producing inert rules and skipping MAC validation `[Intent]`

- **Where:** `Sources/screen-transit/Config.swift:149,188`
- **What:** `fields["source"] ?? "bluetooth"` accepts any string; MAC validation only runs when `source == "bluetooth"`. A typo (`source: bluetoth`) loads cleanly, bypasses validation, and never matches any event.
- **Why it matters:** Contradicts the load-time-validation posture; the rule is silently dead.
- **Fix:** Validate `source` against the known set (currently just `"bluetooth"`) in `buildRule`, erroring like an invalid `trigger`.

### Medium — `getInput(display:)` is dead code whose reply interpretation has already diverged `[Intent]`

- **Where:** `Sources/screen-transit/DDCService.swift:79`
- **What:** No callers anywhere in the repo. It returns the raw 16-bit VCP value, while `setInput` deliberately compares low-byte-only because Dell monitors duplicate `curLo` into `curHi`.
- **Why it matters:** If revived for the natural "verify after switch" enhancement, it returns `0x0F0F` instead of `15` on the very monitor the project tests against.
- **Fix:** Delete it, or route both paths through one shared low-byte-extraction helper.

### Medium — Doc drift: logs are documented "never trimmed" but purged after 7 days `[Intent]`

- **Where:** `Sources/screen-transit/Logger.swift:18,147` vs `screen-transit.TDD.md:246`
- **What:** `maxLogAgeDays = 7` with `purgeOldLogs` on each rotation; the TDD says "rotated daily by filename, never trimmed".
- **Why it matters:** A user diagnosing last week's flap relies on the documented retention and silently loses the files.
- **Fix:** Correct the TDD to state the 7-day purge (or remove the purge if the doc reflects intent).

### Medium — deploy.sh ships a diverged duplicate of the default config template `[Intent]`

- **Where:** `deploy.sh:60-77` vs `Sources/screen-transit/InitService.swift:13`
- **What:** InitService's docstring claims it is "the single source of truth — the Homebrew formula and deploy.sh no longer ship their own copies", but deploy.sh embeds a second full template that has already diverged (its reload comment names the launchd label, InitService's names `brew services`).
- **Why it matters:** Future template edits will miss one copy; the docstring is false today.
- **Fix:** Have deploy.sh delegate config creation to the built binary (`--init`-style path). Candidate for /improve-codebase-architecture.

## Critical & High Findings

### Critical — Invalid config rules are silently dropped; the reject path is dead code `[Correctness + Tests]`

- **Where:** `Sources/screen-transit/Config.swift:129-137` (root cause), call sites at `:81-84`, `:99-102`, `:114-117`
- **What:** `flushRule` calls `fields.removeAll()` *before* returning nil for an invalid rule, so every caller's `else if !currentRule.isEmpty { return nil }` guard sees an empty dictionary and never fires. `buildRule` logs an error, but `parse` returns a config with the rule missing.
- **Why it matters:** Any single-rule typo a user will realistically make (`trigger: conect`, `display: 0`, malformed MAC, single-quoted value) produces a daemon that starts "successfully", reports "started with N rule(s)", and simply never performs the affected switch. This breaks the stated invariant "invalid config → descriptive log + exit(1)" in normal use.
- **Fix:** Make `flushRule` distinguish its three outcomes (no accumulated fields / valid rule / invalid rule) — e.g. return a small enum or check `fields.isEmpty` at the call site before flushing — and propagate invalid up as a load failure. Decide the daemon failure posture together with the KeepAlive finding above.

### High — Fresh clone does not compile: `Version.swift` is generated, gitignored, and has no fallback `[Correctness]`

- **Where:** `Sources/screen-transit/main.swift:6` + `.gitignore:5`
- **What:** `appVersion` is only defined in the build-script-generated `Sources/screen-transit/Version.swift`, which is gitignored and absent from the tree (verified: no other definition exists).
- **Why it matters:** Plain `swift build`, `swift test`, or opening in Xcode on a fresh clone fails with "cannot find 'appVersion' in scope". This also blocks adding any test target. When the file *is* present but stale, direct `swift build` reports the wrong version.
- **Fix:** Commit a fallback `Version.swift` (e.g. `let appVersion = "dev"`) that build.sh/deploy.sh overwrite, or generate it via a SwiftPM build-tool plugin.

### High — Login-keychain password exposed in the process listing `[Security]`

- **Where:** `screen-transit-signing.sh:116` and `:134-138`
- **What:** `security unlock-keychain -p "$KEYCHAIN_PASS"` and `security set-key-partition-list ... -k "$KEYCHAIN_PASS"` put the password in argv. Verified on this host that other local users can read full process arguments via `ps -axo user,args`.
- **Why it matters:** The login-keychain password is, by default, the macOS account login password. Any other local user polling `ps` in a loop during `--init`, `--init --reset`, or a fresh install captures it — full account compromise on a shared Mac.
- **Fix:** Feed both commands through `security -i` (stdin command mode) or a heredoc so the password never appears in argv.

### High — The pure decision core has zero tests, and a test target does not exist `[Tests]`

- **Where:** `Package.swift` (no test target); `Sources/screen-transit/Config.swift:64-206`, `MACAddress.swift:7-22`
- **What:** The YAML line-state machine, `buildRule` validation (legacy `bluetooth_mac` key, display/input bounds, trigger parsing, delay clamping) and MAC normalisation — the single string-equality contract the entire matching path hangs on — are all pure logic, testable today, and untested.
- **Why it matters:** A regression in `MACAddress.normalise` (config MACs and IOBluetooth's lowercase dash-separated MACs must normalise identically) makes the daemon do nothing, with zero errors logged. Characterisation tests on the parser would have caught the Critical finding above immediately.
- **Fix:** Add a test target (requires the Version.swift fix, and cleanest with a core-library split); first tests: MAC normalisation round-trips, parser accept/reject table pinning the intended invalid-rule behaviour, delay-clamp bounds `{"", "abc", "-5", "100", "2.5"} → {1.0, 1.0, 0.0, 30.0, 2.5}`.

### High — DDC byte math, debounce outcomes, and poll transitions are structurally untestable `[Tests]` — candidate for /improve-codebase-architecture

- **Where:** `Sources/screen-transit/DDCService.swift:144-160,191-201,241-254` (packet build/parse inline with dlsym/IOKit calls); `SwitchOrchestrator.swift:11` (concrete `DDCService`, no seam); `BluetoothEventSource.swift:124-147` (static `IOBluetoothDevice.pairedDevices()` call)
- **What:** The asymmetric checksum rules (write XORs in source address 0x51, read-request excludes it, reply seeds with 0x50), the v0.4.7 low-byte skip-compare and double-write retry, the debounce cancel semantics, and the poll true→false disconnect synthesis cannot be reached by any test — each is welded to hardware APIs.
- **Why it matters:** One flipped checksum byte makes every monitor silently NACK; a reverted low-byte compare silently breaks switching on Dell monitors; these exact behaviours were all changed in v0.4.7 with no safety net.
- **Fix:** Extract pure packet build/parse functions, and cut protocol seams for input-switching and connection-state so the orchestrator and poll logic can be driven by fakes. Design the seams in the architecture pass, not ad hoc.

## Medium Findings

### Medium — `--test` crashes on negative input codes and accepts out-of-range ones `[Correctness + Tests]`

- **Where:** `Sources/screen-transit/main.swift:67-74` → `DDCService.swift:73`
- **What:** The input code is parsed as `Int` with no range check, then force-converted via `UInt16(inputCode)`. `screen-transit --test 1 -1` traps at runtime ("Negative value is not representable"); values 256–65535 are silently accepted, inconsistent with the config path's 0–255 rule.
- **Why it matters:** Probing input codes with `--test` is the documented discovery workflow; a crash instead of a usage error is the worst response to experimentation.
- **Fix:** Validate `0...255` in the `--test` argument guard and print usage on violation.

### Medium — Two legal YAML shapes are silently mis-parsed `[Correctness]`

- **Where:** `Sources/screen-transit/Config.swift:80-93` and `:243-249`
- **What:** (a) Zero-indent sequence items (`rules:` followed by `- name: ...` at column 0 — a very common style) are dropped by the `indentation == 0` branch; the following fields accumulate into a name-less rule that is then silently discarded. (b) `stripQuotesAndComments` handles double quotes only, so `device_id: 'AA:BB:CC:DD:EE:FF'` keeps its quotes and fails MAC validation.
- **Why it matters:** Both produce the silent-idle daemon; combined with the Critical finding, the user gets no signal at all.
- **Fix:** Treat `- `-prefixed lines as rule starts once inside `rules:` regardless of indentation; strip single quotes symmetrically. Also consider erroring on tab-indented lines (tabs count as indentation 0 today).

### Medium — Bluetooth device names reach terminal-tailed logs unsanitised `[Security]`

- **Where:** `Sources/screen-transit/BluetoothEventSource.swift:79-83`, `SwitchOrchestrator.swift:43-59`
- **What:** Device names — fully attacker-controlled by any nearby radio, up to ~248 bytes — are interpolated verbatim into stderr and the daily log. Names containing ANSI/OSC escapes attack whoever runs the documented `tail -f` troubleshooting flow (title set, clipboard write, fake log lines via embedded newlines).
- **Fix:** Sanitise names before logging: strip/escape control characters (< 0x20 and 0x7F) and cap length.

### Medium — `ST_KEYCHAIN_PASS` exported to the entire deploy.sh child tree `[Security]`

- **Where:** `deploy.sh:35`
- **What:** The plaintext keychain password is `export`ed before `sudo`, `swift build`, and the signing script, so every descendant process (including any build plugin) inherits it.
- **Fix:** Don't export; scope it to the single invocation: `ST_KEYCHAIN_PASS="$KEYCHAIN_PASS" ./screen-transit-signing.sh ...`, and unset the local immediately after.

### Medium — Wrong keychain password is silently swallowed; setup reports success `[Correctness]`

- **Where:** `screen-transit-signing.sh:116` and `:134-138`
- **What:** `security unlock-keychain ... || true` and `set-key-partition-list ... >/dev/null 2>&1 || true` discard failures. A typoed password means the partition list is never set, yet `--init` prints "Setup complete".
- **Why it matters:** The user later gets exactly the "codesign wants to access key" popup this script exists to prevent, with no clue why.
- **Fix:** Check `unlock-keychain`'s exit status to validate the password up front; fail loudly if `set-key-partition-list` errors.

### Medium — openssl failures abort the signing script with no diagnostic `[Correctness]`

- **Where:** `screen-transit-signing.sh:100-114`
- **What:** Both `openssl` invocations discard stderr under `set -euo pipefail`, so any failure kills the script silently; InitService then prints only "Setup finished with errors". The `-addext` flag may not exist on the LibreSSL shipped with macOS 12, the package's declared minimum (unconfirmed — verify on Monterey).
- **Fix:** Keep or capture stderr and print it on failure; guard `-addext` with a capability check.

### Medium — Every triggered event leaks a DispatchWorkItem through a retain cycle `[Concurrency]`

- **Where:** `Sources/screen-transit/SwitchOrchestrator.swift:78-80,98-101`
- **What:** The work item's closure captures the `var work: DispatchWorkItem!` box that holds the item itself (`!work.isCancelled` check), a permanent item → closure → box → item cycle. Removal from `pendingWork` doesn't break it.
- **Why it matters:** The daemon's target workload — a multi-host keyboard flapping all day — accumulates leaked items, rules, and `self` references without bound in a forever-process.
- **Fix:** The `isCancelled` check is dead code on the serial main queue (GCD already skips items cancelled before start). Drop the self-referential capture: `DispatchWorkItem { [weak self] in ... }`.

### Medium — No teardown path: timer never invalidated, connect notification never unregistered `[Concurrency]`

- **Where:** `Sources/screen-transit/BluetoothEventSource.swift:20,27,112-118`
- **What:** Safety rests entirely on the documented convention that main.swift holds the source strongly until exit. If that is ever violated (config reload, future refactor), the `IOBluetoothUserNotification`'s unsafe target reference makes a delivered notification a use-after-free crash.
- **Fix:** Add `deinit { pollTimer?.invalidate(); connectNotification?.unregister() }` and a `stop()` on the `EventSource` protocol so the invariant is code, not comment.

### Medium — Blocking DDC I/O (~100 ms deterministic sleeps) runs on the main queue `[Concurrency]`

- **Where:** `SwitchOrchestrator.swift:103` + `DDCService.swift:217,310-317`
- **What:** Each `setInput` sleeps ~90–110 ms on the main thread (write retries + 50 ms read wait) plus unbounded private-API call time. Currently benign: poll ticks are edge-detected, so a delayed tick still sees transitions.
- **Why it matters:** Multiple simultaneous rules serialize N×100 ms; an I2C stall against an unresponsive display blocks all event processing. **Caution:** moving work items off `.main` without also moving `pendingWork` and `Log` access breaks the single-thread confinement that currently makes this code race-free — a design decision for the architecture pass, not a drive-by fix.

## Recommended Action Order

1. **Commit a fallback `Version.swift`** — smallest fix, unblocks `swift build`/`swift test` for everything below.
2. **Fix the config-failure posture as one unit** (Critical dead reject-path + KeepAlive crash loop + unknown-source acceptance + YAML shape handling). One design decision needed first: daemon logs-and-idles on bad config, CLI exits 1.
3. **Orchestrator/event-source pass:** debounce re-key to `(source, deviceIdentifier, display)` + duplicate-name rejection, retain-cycle fix, teardown (`deinit`/`stop()`).
4. **Display enumeration filter** (`Location == "External"`) — verify against a real docked setup.
5. **Signing/deploy script pass:** password via stdin, unexported secret, wrong-password detection, openssl diagnostics.
6. **Small fixes:** `--test` range validation, log sanitisation, delete/fix `getInput`, TDD log-retention correction.
7. **Run /improve-codebase-architecture** for the structural items: hardware seams (DDC packet purity, input-switching + connection-state + scheduler protocols), config-template single-sourcing, and the queue-confinement question — then build the test suite on those seams (pure-logic tests from step 1's unblock can land earlier).

## What Looked Good

The DDC/CI quirk handling is exemplary: the checksum asymmetry, low-byte comparison, and double-write retry are all implemented exactly as documented, with the hardware rationale recorded. The single-threaded confinement design (everything on the main run loop) is sound and makes the feared races non-existent. InitService's process execution (fixed argv, no shell), temp-file handling (`mktemp -d` + EXIT trap), and `/dev/tty` echo restoration (`defer` on every path) are all careful. MAC normalisation is applied consistently on both the config and event paths.
