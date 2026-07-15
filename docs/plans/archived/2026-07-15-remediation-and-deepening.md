# Plan: Remediation & Architecture Deepening (2026-07-15)

## Context

This plan merges two reviews performed against the clean `main` @ v0.4.7 baseline:

- **Code review:** `docs/reviews/code-review-2026-07-15.md` — 1 Critical, 6 High,
  13 Medium findings, each pinned to `file:line` with trigger and fix direction.
- **Architecture review:** `docs/reviews/architecture-review-2026-07-15-1518.html` —
  eight deepening candidates, all approved by the user on 2026-07-15.

**Precedence rule:** if an item's text disagrees with the code-review report about
*what* is broken or *where*, the report wins and the deviation must be recorded as a
dated `NOTES (<YYYY-MM-DD>): ...` line under the item's heading. If the codebase
contradicts an item's assumptions in a way that changes the approach, stop and report
BLOCKED — do not improvise.

**Reference designs:** the branch `backup/main-2026-07-15-stale-base` holds a prior
implementation round built on a stale base. Where an item names a backup commit or
file, consult it via `git show backup/main-2026-07-15-stale-base:<path>` — but it is
**reference material, never a copy source**. The backup predates v0.4.7: its
`BluetoothEventSource` uses the obsolete notification-based disconnect design (the
current code polls — deliberate, documented), and it has no `InitService.swift` or
`DoctorService.swift`. Anything ported must be adapted to the current code by hand.

Project mission (for orientation): screen-transit is a zero-dependency macOS daemon
(Swift 5.9, Apple Silicon, macOS 12+) that watches Bluetooth connect/disconnect events
via IOBluetooth (connect notifications + 1 s `isConnected()` polling for disconnects)
and switches external monitor inputs by sending DDC/CI VCP `0x60` commands over I2C
through private `IOAVService` APIs resolved via `dlsym`. It runs as a launchd user
agent. Config is a hand-rolled YAML parser reading `~/.config/screen-transit/config.yaml`.

Domain vocabulary comes from `CONTEXT.md` (Rule, Trigger, Event Source, Switch
Orchestrator, Input Switch, Input Switching, DDC module, Delay Window, Delay
Scheduler, Reconnection Storm). Use it in code comments, doc updates, and test names.

## Conventions and plan-wide verification

- Implementers and verifiers must apply the **coding-standards** skill
  (`~/.claude/skills/coding-standards/SKILL.md`), including the Swift extensions
  (`references/coding-standards.swift.md`, `references/testing.swift.md`) and, for
  item 14, `references/security.md`. Tests use XCTest; mock via protocols and
  dependency injection; test files named `{SourceFile}Tests.swift`.
- Plan-wide verify commands (run for every Swift item unless the item says otherwise):
  - `swift build -c release`
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
    (the active toolchain on this machine is Command Line Tools, which lacks XCTest;
    do NOT run `xcode-select --switch` — use the `DEVELOPER_DIR` prefix.)
- Shell-script items verify with `bash -n <script>` plus the item's grep-based
  acceptance checks.
- Commit messages: conventional style, one commit per item. No co-author trailers,
  no "Generated with" footers.
- Each item lists its own documentation updates. There is no separate docs item —
  a doc amendment belongs to exactly the item that changes the behavior it describes.

## Explicitly NOT in this plan

- No config-file watcher, no display-matching-by-serial, no `--status`, no
  `--dry-run` (TDD "Future Enhancements" stay future).
- No moving Input Switches off the main queue — item 9 records this as ADR-0001;
  the Delay Scheduler seam makes it a one-adapter change later.
- No Homebrew formula / tap changes (the formula lives outside this repo).
- No CI pipeline setup. No version bump or release — the user releases separately
  via their brew-release flow.
- No `DoctorService` pipe-drain hardening (the review dropped it as speculative).
- No re-porting of backup commit `f95ecaa` (arm-disconnect-notifications) — it is
  obsolete under the v0.4.7 polling design.

## Manual hardware checklist (after the plan completes)

These cannot be verified by an agent and must be confirmed by the user on real hardware:

1. Items 8–9: flap a multi-host keyboard (channel-switch away and back within the
   Delay Window) → exactly one net Input Switch; disconnect rules still fire
   (check the daily log in `~/Library/Logs/screen-transit/`).
2. Item 11: on a MacBook with an external display attached, `screen-transit
   --list-displays` numbering must match `m1ddc display list`, and `--test` must
   switch the external display (not the embedded panel).
3. Item 13: `./deploy.sh` on a machine without a brew install → config file created
   by the binary, agent starts.
4. Item 14: `screen-transit --init --reset` end-to-end → one password prompt, no
   "codesign wants to access key" popup afterwards; a deliberately wrong password
   must fail loudly at the prompt, not report "Setup complete".
5. End-to-end regression after item 7: `screen-transit --debug --test <display>
   <input>` run twice → second run logs a valid DDC/CI read reply and "already on
   input …, skipping" (proves the DDCPacket refactor is byte-identical on real
   hardware).

---

## 1. Split the package into ScreenTransitCore + executable, add the test target, make fresh clones build — ✅ DONE (2026-07-15)

**Source:** architecture review candidate 1 (Strong); code review High — "Fresh clone
does not compile: Version.swift is generated, gitignored, and has no fallback"
(`main.swift:6`, `.gitignore:5`); code review High — "The pure decision core has zero
tests, and a test target does not exist" (partial: infrastructure + first tests).

**Why:** everything lives in one executable target whose `main.swift` is top-level
code — nothing is importable by a test target, and `appVersion` only exists after a
shell script has run. Every later Swift item adds tests; this item is the enabler.

**What to do:**

1. Restructure `Package.swift` into three targets:
   - `.target(name: "ScreenTransitCore", path: "Sources/ScreenTransitCore",
     linkerSettings: [.linkedFramework("IOBluetooth")])` — move (with `git mv`)
     `Config.swift`, `MACAddress.swift`, `Logger.swift`, `EventSource.swift`,
     `BluetoothEventSource.swift`, `SwitchOrchestrator.swift`, `DDCService.swift`,
     `InitService.swift`, `DoctorService.swift`.
   - `.executableTarget(name: "screen-transit", path: "Sources/screen-transit",
     dependencies: ["ScreenTransitCore"])` — keeps only `main.swift` and
     `Version.swift`. The binary name must remain `screen-transit` (Homebrew and
     launchd depend on it).
   - `.testTarget(name: "ScreenTransitCoreTests", dependencies: ["ScreenTransitCore"],
     path: "Tests/ScreenTransitCoreTests")`.
2. Add `public` to exactly the API surface `main.swift` uses, plus needed public
   initializers. Everything else stays internal; tests use
   `@testable import ScreenTransitCore`.
3. Fix version handling so fresh clones build: remove
   `Sources/screen-transit/Version.swift` from `.gitignore` and commit the file with
   the current `VERSION` content (`0.4.7`); change the generation step in `build.sh`
   and `deploy.sh` to rewrite the file **only when its content differs** (avoids a
   dirty tree on every build). (Item 2 replaces this with a plugin; commit the
   interim state anyway so the plan is resumable.)
4. First real tests, proving the infrastructure: `MACAddressTests.swift` covering at
   minimum — `normalise("aa-bb-cc-dd-ee-ff") == "AA:BB:CC:DD:EE:FF"` (the
   radio-vs-config round trip); `isValid` accepts the normalized form; `isValid`
   rejects 5-octet, 1-hex-digit-octet, non-hex, and separator-free (`"AABBCCDDEEFF"`)
   inputs.
5. Docs: update the README Development section and the TDD "Project Structure" +
   `Package.swift` excerpt to the new layout; state that `swift build` / `swift test`
   work from a fresh clone.

**Reference:** backup commit `5a70412` (same split, minus Init/Doctor). The prior
round confirmed `git log --follow` shows the moves as renames.

**Out of scope:** any behavioral change to moved code.

**Verify:**
- `swift build -c release` → succeeds from a clean checkout
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` → tests pass
- `git ls-files --error-unmatch Sources/screen-transit/Version.swift` → tracked
- `swift run screen-transit --version` → prints `0.4.7`
- `bash -n build.sh && bash -n deploy.sh`

**Acceptance:** all Verify commands pass; the nine core source files live under
`Sources/ScreenTransitCore/`; `git log --follow` shows renames, not delete+add.

## 2. Single-source the version via a SwiftPM build-tool plugin — ✅ DONE (2026-07-15)

Depends on item 1.

NOTES (2026-07-15): The item's Docs bullet names only the README, but item 1 had
left stale "Version.swift is committed / build.sh & deploy.sh rewrite it" claims in
`screen-transit.TDD.md` (file tree, Package.swift excerpt, prose, build snippet).
Per the plan's doc-ownership convention (a doc amendment belongs to the item that
changes the behavior it describes) these were corrected here alongside the README.
Also: the shell-comment wording in build.sh/deploy.sh avoids the literal string
"Version.swift" so the `grep -c "Version.swift"` gate returns 0.

**Source:** architecture review candidate 1 (version knowledge leaves the shell
scripts); code review High (the stale-version half of the Version.swift finding).

**Why:** after item 1 the version lives in two places (`VERSION` and the committed
`Version.swift`) and the build scripts still mutate source. A build-tool plugin
generates `Version.swift` into the build directory from `VERSION` at build time —
one source, no dirty tree, correct even for direct `swift build`.

**What to do:**

1. Port `Plugins/GenerateVersion/plugin.swift` and the `Package.swift` wiring from
   the backup branch (`git show backup/main-2026-07-15-stale-base:Plugins/GenerateVersion/plugin.swift`
   and its `Package.swift`). The plugin attaches to the executable target.
2. Delete the tracked `Sources/screen-transit/Version.swift`; remove the generation
   blocks from `build.sh` and `deploy.sh` entirely.
3. Docs: README Development section — version is managed via `VERSION` alone;
   correct the sentence claiming build.sh/deploy.sh inject Version.swift.

**Verify:**
- `swift build -c release && swift run screen-transit --version` → prints `VERSION`
  content, with no `Version.swift` under `Sources/`
- `git status --porcelain` after a build → empty (no dirty tree)
- `grep -c "Version.swift" build.sh deploy.sh` → `0` in both
- plan-wide test command passes

**Acceptance:** version prints correctly from a fresh clone with no shell script run;
`VERSION` is the single source.

## 3. Logger sink seam + Bluetooth device-name sanitization — ✅ DONE (2026-07-15)

Depends on item 1.

NOTES (2026-07-15): The item says "cap interpolated device names at the two call
sites"; under the v0.4.7 polling design there is exactly ONE radio-supplied
device-name interpolation — `BluetoothEventSource.deviceDidConnect` (`device.name`,
capped to 64 here). The code review's second location (`SwitchOrchestrator.swift:43-59`)
interpolates the normalised MAC identifier and the config-supplied `rule.name`, neither
of which is a radio-controlled device name, so no cap was added there; the new
seam-level sanitization escapes control characters in those messages anyway. Deviation
authorized by the plan precedence rule (codebase reality wins). Also: sanitization is
done centrally in `Log` before dispatching to the sink (escaping to visible `\xHH`),
rather than the backup's `Log.sanitized(...)` strip-at-call-site helper, per the item's
"sanitize at the seam / visible escapes" direction. TDD Logger section also gained a
sentence documenting the sink seam alongside the required retention fix (doc-ownership
convention).

**Source:** architecture review candidate 8 (Worth exploring); code review Medium —
"Bluetooth device names reach terminal-tailed logs unsanitised"
(`BluetoothEventSource.swift:79-83`, `SwitchOrchestrator.swift:43-59`); code review
Medium (Intent) — "Docs promise logs are never trimmed; code deletes them after
7 days" (`Logger.swift:18,147` vs TDD:246).

**Why:** `Log` is a global static that unconditionally writes stderr **and** real
files under `~/Library/Logs/screen-transit/` — every test added by later items would
spray files into the developer's home directory. Separately, device names arrive
from unauthenticated nearby radios and flow into logs users `tail -f` in a terminal:
ANSI/OSC escapes and embedded newlines are a real injection vector.

**What to do:**

1. Introduce a minimal sink seam behind the existing `Log.debug/info/error` face:
   a `LogSink` protocol with the production adapter preserving current behavior
   byte-for-byte (timestamps, stderr + dated file, directory creation, 7-day purge)
   and a capture adapter for tests (`Log.sink` swappable, default = production).
   Call sites do not change.
2. Sanitize at the seam: before a line is written, replace control characters
   (bytes < 0x20 and 0x7F) in the *message* portion with visible escapes (e.g.
   `\x1B`) so no raw escape or newline ever reaches a sink. Cap interpolated device
   names at the two call sites to a sane length (e.g. 64 chars) — reference backup
   commit `d961233` for prior art, adapting freely.
3. Tests (using the capture sink): a name containing `\u{1B}]0;pwned\u{07}` and one
   containing `\n` produce single, escaped log lines; debug lines suppressed when
   `isDebugEnabled == false`; ordinary names pass through unchanged.
4. Wire the test target so every suite runs against the capture sink by default
   (e.g. a shared `setUp` helper), keeping `~/Library/Logs` untouched by `swift test`.
5. Docs: fix TDD:246 — logs are rotated daily by filename and **purged after 7 days**
   (`maxLogAgeDays`), not "never trimmed".

**Out of scope:** changing log format, levels, or file locations.

**Verify:** plan-wide commands; additionally run
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` and confirm no
new files appear under `~/Library/Logs/screen-transit/` during the run.

**Acceptance:** capture sink exists and is used by tests; escape/newline tests pass;
TDD claim corrected.

## 4. Expose `parse` as the Config module's test surface + characterization tests — ✅ DONE (2026-07-15)

Depends on items 1 and 3.

**Source:** architecture review candidate 5 (Strong); code review High — "The pure
decision core has zero tests" (parser half).

**Why:** `ConfigLoader.parse` and every helper are `private` behind the file-IO
`load(from:)`, so a string-in test is impossible today. Characterization tests must
pin the *current accepted* behavior before item 5 changes the rejection behavior.

**What to do:**

1. Change `parse(_:)` from `private` to `internal` (visible via `@testable import`).
   `load(from:)` keeps its public signature and shrinks to file-read + `parse`.
   No parsing logic changes in this item.
2. `ConfigTests.swift`, string-in, covering current *accepting* behavior:
   - a two-rule config (double-quoted MAC + inline comment on one field; the second
     rule using the legacy `bluetooth_mac` key) → both rules parse, identifiers
     normalized, `source` defaults to `"bluetooth"`;
   - delay clamp table: `{"", "abc", "-5", "100", "2.5"}` →
     `{1.0, 1.0, 0.0, 30.0, 2.5}` (absent key and non-numeric fall back to 1.0);
   - `rules:` present but empty → zero rules, non-nil config (the "running idle" path);
   - trigger parsing accepts exactly `connect` / `disconnect`.
3. Do **not** write tests asserting that invalid rules are dropped — item 5 changes
   that; only pin behavior that must survive.

**Reference:** backup commit `798d057` for test shapes (its assertions about
rejection reflect the *post-fix* behavior — do not copy those into this item).

**Verify:** plan-wide commands.

**Acceptance:** `parse` reachable from tests; the characterization suite passes
against unmodified parsing logic.

## 5. Config fail-fast: fix the dead reject path and harden validation — ✅ DONE (2026-07-15)

Depends on item 4.

**Source:** code review **Critical** — "Invalid config rules are silently dropped;
the reject path is dead code" (`Config.swift:129-137`, call sites `:81-84`,
`:99-102`, `:114-117`); Medium — "Two legal YAML shapes are silently mis-parsed"
(`Config.swift:80-93,243-249`); Medium (Intent) — "Unknown `source:` values silently
accepted" (`Config.swift:149,188`); High (Intent, the duplicate-name half) —
"duplicate-named rules cancel each other" (`SwitchOrchestrator.swift:76`).
Architecture review candidate 5 (registry half).

**Why:** `flushRule` calls `fields.removeAll()` *before* returning nil, so every
`else if !currentRule.isEmpty { return nil }` guard is unreachable — any rule typo
is logged but the config loads "successfully" without that rule.

**What to do:**

1. Make `flushRule` distinguish its three outcomes (no accumulated fields / valid
   rule / invalid rule) — e.g. a small enum — and propagate *invalid* out of `parse`
   as a load failure. An invalid rule must fail the whole config.
2. Add an `EventSourceType` registry in `EventSource.swift` (reference the backup's
   version: `static let bluetooth`, `static let all: Set<String>`); `buildRule`
   rejects `source` values not in `EventSourceType.all`, in the same style as an
   invalid `trigger`. Replace the string literal `"bluetooth"` default and
   `BluetoothEventSource.sourceType` with the constant.
3. Reject duplicate rule `name`s at the end of `parse` with a descriptive error.
4. Accept the two mis-parsed legal YAML shapes: (a) `- `-prefixed lines at
   indentation 0 are rule starts once `isParsingRules` is true; (b)
   `stripQuotesAndComments` strips single quotes symmetrically with double quotes.
5. Reject tab-indented lines with an explicit error naming the line (today a tab
   counts as indentation 0 and silently mangles the rule).
6. Extend `ConfigTests.swift` with the reject table: `trigger: conect`, `display: 0`,
   `input: 256`, malformed MAC, unknown `source`, duplicate names, tab indent →
   all fail the load; zero-indent `- name:` items and single-quoted values → parse
   correctly.
7. Docs: TDD "Config fields" table and §Config.swift — invalid rule now fails the
   load (posture of the *daemon* on failure is item 6's concern); note the two
   YAML shapes now accepted and the tab rejection.

**Reference:** backup commit `54bf690` (same intent; adapt, current parser differs).

**Verify:** plan-wide commands.

**Acceptance:** reject-table tests pass; characterization tests from item 4 still
pass (except any the item explicitly updates with a NOTES line); no rule is ever
silently dropped.

## 6. Daemon failure posture: bad config idles instead of crash-looping — ✅ DONE (2026-07-15)

Depends on item 5.

NOTES (2026-07-15): The Verify shell-check as literally written (point-`HOME` at a
scratch dir holding the bad config) does NOT work on macOS: the codebase resolves the
config path via `FileManager.default.homeDirectoryForCurrentUser`
(`main.swift:93`, and identically in `InitService`, `DoctorService`, `Logger`), which
reads the password database and ignores `$HOME` (confirmed empirically —
`NSHomeDirectory()` ignores it too). Changing config-path resolution to honour `$HOME`
is a codebase-wide behavioural change outside this item's failure-posture scope, so it
was not done. The posture was instead verified by temporarily swapping the real
`~/.config/screen-transit/config.yaml` for the bad one (trap-guarded backup + restore):
no-arg invocation logged the loader error + `running idle` hint + `0 rule(s)` and
stayed alive > 3 s; the real config was restored unchanged. Implementation follows the
item's "What to do" exactly (`ScreenTransitConfig.empty` added as the public
zero-rule idle config the executable target uses on load failure).

**Source:** code review Medium (Intent) — "`exit(1)` on invalid config collides with
`KeepAlive=true` in a permanent crash loop" (`main.swift:95-97` +
`launchd/com.screen-transit.agent.plist:14-15`), marked "warrants revisiting
screen-transit.TDD.md".

**Decision (approved direction — implementer applies, does not re-litigate):**
daemon mode (invocation with no subcommand, with or without `--debug`) logs the
descriptive config error and **stays up idle**, exactly like the documented
empty-rules case; subcommand invocations (`--test`, `--list-displays`, `--init`,
`--doctor`) keep `exit(1)` semantics on failure. Rationale: launchd runs the no-arg
form with unconditional `KeepAlive`; exiting produces an infinite respawn loop that
spams the log, while an idle daemon with a clear ERROR line is diagnosable and
recovers on the next restart after the user fixes the config.

**What to do:**

1. In `main.swift`'s daemon path: on config load failure, `Log.error` the loader's
   message plus a hint (`config invalid — running idle; fix
   ~/.config/screen-transit/config.yaml and restart the agent`), then proceed to the
   run loop with zero rules instead of `exit(1)`.
2. `ConfigLoader.load` must surface *why* (it currently returns nil and logs
   internally — keep that contract if item 5 hasn't already made the error message
   available to the caller; the log line is the user-facing surface either way).
3. Docs: TDD §Config.swift ("logs and aborts on error" → new posture), §launchd
   edge-case note; README Configuration section one-liner.

**Verify:**
- plan-wide commands
- shell check: `printf 'rules:\n  - name: "x"\n    trigger: nope\n' > /tmp/st-bad.yaml`
  then run the built binary with `HOME` pointed at a scratch dir containing that
  config; assert the process is still alive after 3 s and stderr contains
  `running idle` (kill it afterwards). Script this in the item.

**Acceptance:** bad config + no-arg invocation → alive and idle with a clear error;
`--test` with bad config still exits non-zero.

## 7. Extract pure DDCPacket functions; delete dead `getInput` — ✅ DONE (2026-07-15)

Depends on item 1.

**Source:** architecture review candidate 2 (Strong, internal-seam half); code review
High — "DDC byte math … structurally untestable" (`DDCService.swift:144-160,
191-201,241-254`); Medium (Intent) — "`getInput(display:)` is dead code, and its
dormant reply-interpretation has already diverged" (`DDCService.swift:79`).

**Why:** the hard-won packet knowledge (write checksum XORs source address `0x51`;
read-request checksum *excludes* it; reply checksum seeds `0x50`; Dell low-byte
compare) lives inline with dlsym/I2C calls — one flipped byte silently breaks every
monitor, and no test can catch it.

**What to do:**

1. Create `DDCPacket.swift` in ScreenTransitCore: pure, IOKit-free functions —
   `buildSetVCP(code:value:) -> [UInt8]`, `buildReadRequest(code:) -> [UInt8]`,
   `parseVCPReply(_:expectedCode:) -> UInt16?`, and a
   `matchesLowByte(_ current: UInt16, _ inputCode: Int) -> Bool` helper that owns
   the Dell U3423WE low-byte rule. Start from the backup's `DDCPacket.swift`
   (commits `05314e0`, `ac67365`) and reconcile byte-for-byte against the *current*
   `writeVCP`/`readVCP`/`setInput` before changing any caller — the current code is
   the authority on the wire format.
2. Rewire `writeVCP`/`readVCP`/`setInput` to consume DDCPacket; the IOKit plumbing
   (`openAVService`, `writeI2C`, `readI2C`, retry loop, sleeps) is untouched.
3. Delete `getInput(display:)` (zero callers, verified in the review). Add a one-line
   comment near `parseVCPReply` noting the future "verified switch outcome"
   enhancement should be built on it.
4. `DDCPacketTests.swift`: write packet for (0x60, 15) equals
   `[0x84, 0x03, 0x60, 0x00, 0x0F, checksum]` with checksum
   `0x6E^0x51^0x84^0x03^0x60^0x00^0x0F`; read request checksum excludes `0x51`
   (assert the exact bytes); valid 11-byte reply parses to `curHi<<8|curLo`;
   corrupted checksum → nil; NACK (`reply[3] != 0x00`) → nil; echoed-code mismatch
   → nil; wrong length → nil; `matchesLowByte(0x0F0F, 15) == true`,
   `matchesLowByte(0x0F0F, 0x0F0F) == false`.
5. Docs: TDD §DDCService.swift — mention DDCPacket as the tested home of the packet
   math; remove the `getInput` implication if any.

**Out of scope:** any change to retry counts, sleeps, or the I2C call sequence.

**Verify:** plan-wide commands. Manual checklist entry 5 covers the on-hardware
byte-identity check.

**Acceptance:** DDCPacket tests pass; `DDCService` compiles against them; `getInput`
gone; no IOKit imports in `DDCPacket.swift`.

## 8. Cut the Input Switching and Delay Scheduler seams — ✅ DONE (2026-07-15)

Depends on items 1 and 7.

**Source:** architecture review candidates 2 (external-seam half) and 3 (Strong);
code review High — "debounce outcomes … structurally untestable"
(`SwitchOrchestrator.swift:11`); CONTEXT.md names both interfaces as if they exist.

**Why:** the Switch Orchestrator binds the concrete `DDCService` struct and an inline
`DispatchQueue.main.asyncAfter` — the "recording fake" and "manual scheduler"
CONTEXT.md promises cannot be built without editing the orchestrator in place.

**What to do:**

1. `InputSwitching` protocol (`setInput(display:inputCode:) -> Bool`); `DDCService`
   conforms. Port the shape from the backup's `SwitchOrchestrator.swift` (commit
   `1bfe7bd`, protocol only — not its event handling).
2. `DelayScheduler.swift`: protocol
   (`schedule(after seconds: TimeInterval, execute work: DispatchWorkItem)`) +
   `MainQueueDelayScheduler` production adapter — port from the backup (commit
   `c81df7a`), it carries over cleanly.
3. Orchestrator init becomes
   `init(config:inputSwitcher:scheduler: DelayScheduler = MainQueueDelayScheduler())`;
   `main.swift` wiring updated. Debounce keying and work-item construction are
   **not** changed in this item (that is item 9).
4. Test doubles in the test target: `RecordingInputSwitcher` (appends
   `(display, inputCode)`, configurable return) and `ManualDelayScheduler` (holds
   scheduled work with its delay; `fire(at:)`/`fireAll()` executes pending items
   deterministically — see backup tests commit `3d19c16` for the shape).
5. Seam-proving tests with a stub Event Source: one matching event → after
   `fireAll()` exactly one recorded Input Switch with the rule's display/input;
   non-matching device/trigger/source → zero.
6. Docs: TDD §SwitchOrchestrator — constructor and seams; CONTEXT.md needs no new
   terms (Input Switching and Delay Scheduler are already defined — the code now
   matches the vocabulary).

**Verify:** plan-wide commands.

**Acceptance:** orchestrator has no compile-time dependency on `DDCService` beyond
the conformance; seam-proving tests pass without sleeps.

## 9. Target-keyed debounce, retain-cycle fix, deterministic Reconnection Storm tests — ✅ DONE (2026-07-15)

Depends on item 8.

NOTES (2026-07-15): The item's "compare stored item identity before removing"
guard cannot reference the work item inside its own `let work = …` closure (a
`let` is unreachable in its own initializer, and capture lists evaluate eagerly so
`[weak work]` would capture nil). It is implemented with a tiny private
`WorkItemBox` holding a **weak** back-reference to the item, set after creation;
the completion compares `self.pendingWork[key] === box.item`. This preserves true
`===` identity while keeping the closure free of the self-referential strong
capture that caused the leak (box → work is weak, so no cycle). The backup's
reference orchestrator removes unconditionally (no guard); the guard here follows
the item's literal instruction. On the serial main queue the guard is defensive —
a superseded item is cancelled and its body never runs (GCD/`perform()` skip
cancelled items, verified empirically) — but it documents and protects the
invariant per the item.

**Source:** code review High — "Reconnection-storm debounce never engages for
connect/disconnect rule pairs; duplicate-named rules cancel each other"
(`SwitchOrchestrator.swift:76,98-101`); Medium — "Every triggered event leaks a
DispatchWorkItem through a retain cycle" (`:78-80,98-101`); architecture review
candidate 3 (re-key half + ADR).

**Why:** `pendingWork` is keyed by `rule.name`, so the documented collapse ("a
disconnect immediately followed by a reconnect within the delay window collapses to
a single net action") never happens for the connect/disconnect rule pairs the default
config ships — and the work item's closure captures the `var work:
DispatchWorkItem!` box holding the item itself, leaking one item per event forever.

**What to do:**

1. Re-key `pendingWork` by switch target — `"\(rule.source)|\(rule.deviceIdentifier)|\(rule.display)"`
   — so an opposite-Trigger Rule for the same device and display supersedes the
   pending Input Switch. (The backup's `pendingWork` comment documents exactly this
   key; port the idea, write the code against the current orchestrator.)
2. Rebuild the work item without the self-referential capture:
   `let work = DispatchWorkItem { [weak self] in … }`; drop the `isCancelled` check
   (dead code on a serial queue — GCD skips items cancelled before start). Keep the
   completion-side `pendingWork.removeValue(forKey:)` keyed by the new key, guarded
   so a superseded item does not remove its successor (compare stored item identity
   before removing).
3. Deterministic tests via `ManualDelayScheduler` + `RecordingInputSwitcher`:
   - disconnect then connect for the same device+display within the Delay Window →
     exactly one Input Switch (the newer);
   - same Rule re-fired twice → one Input Switch;
   - two Rules on different displays for the same device → both fire;
   - two same-named Rules on different displays (construct the config in code —
     item 5 rejects this from YAML) → both fire (key no longer collides).
4. Docs: TDD:220 and TDD:374 — collapse is per switch target, not per rule name.
   Create `docs/adr/0001-main-queue-confinement.md` (first ADR): Input Switches stay
   main-queue-confined; the known cost (~100 ms blocking DDC I/O per switch, code
   review Medium) is accepted; moving off-main later requires a new Delay Scheduler
   adapter **plus** making `pendingWork` and the Logger sink thread-safe — do not do
   it as a drive-by. Follow `~/.claude/skills/grill-with-docs/ADR-FORMAT.md`.

**Verify:** plan-wide commands. Manual checklist entry 1 covers real-hardware flap.

**Acceptance:** all four storm tests pass deterministically (no sleeps); ADR-0001
exists; TDD wording matches the implemented contract.

## 10. Connection-state seam + `stop()` teardown for the Bluetooth Event Source — ✅ DONE (2026-07-15)

Depends on items 1 and 8 (test doubles).

NOTES (2026-07-15): Per the step-4 judgment call, tests seed via a split `start()`
rather than a `testable start` flag: the IOBluetooth `register(...)` call stays in
`start()`, and the baseline-seeding loop is extracted into an internal
`seedDisconnectBaseline()` that tests call directly (no Timer, no registration),
then advance the machine with `pollTick()`. The `ConnectionStateReading` protocol and
its production `IOBluetoothConnectionStateReader` adapter live in
`BluetoothEventSource.swift` (co-located with the source that owns them, matching the
`InputSwitching`/`DelayScheduler` seam style). The "stop() → pollTick emits nothing"
acceptance is enforced by a private `isStopped` flag that `pollTick()` guards on, since
`stop()` in tests has no live Timer/notification to invalidate. `SwitchOrchestratorTests`'
`FakeEventSource` gained an empty `stop()` to satisfy the widened `EventSource` protocol.

**Source:** architecture review candidate 4 (Strong, fresh design); code review
Medium — "No teardown path" (`BluetoothEventSource.swift:20,27,112-118`); code
review High (tests) — poll transition logic untestable (`:124-147`).

**Why:** the poll state machine is pure `[String: Bool]` logic except one impure
call (`isDeviceCurrentlyConnected` → `IOBluetoothDevice.pairedDevices()`), yet it is
the sole trigger for every disconnect Rule and cannot be tested; and with no
`stop()`, the run-loop `Timer` and `IOBluetoothUserNotification` (an *unsafe*
target reference — deallocation means use-after-free, not a leak) live forever on a
comment-enforced convention.

**Do NOT port the backup branch's `BluetoothEventSource`** — it predates the polling
design (notification-based, `shouldArmDisconnect`). This item is a fresh design
against the current file.

**What to do:**

1. Inject a connection-state reader: a one-method protocol
   (`ConnectionStateReading: func isConnected(_ identifier: String) -> Bool`) with
   the production adapter wrapping the current `pairedDevices()` lookup, defaulted
   in `init` so `main.swift` barely changes. A scripted fake in tests returns
   per-identifier sequences.
2. Make the tick drivable: extract the body of the Timer callback into an internal
   `pollTick()` the tests call directly; extract the connect-notification handling
   into an internal `handleConnect(identifier:name:)` that the `@objc` selector
   delegates to (the selector keeps the `IOBluetoothDevice` unwrapping).
3. Lifecycle: add `stop()` to the `EventSource` protocol; `BluetoothEventSource.stop()`
   invalidates `pollTimer` and calls `connectNotification?.unregister()`, both
   idempotent; `deinit` calls `stop()`.
4. Tests (fake reader + fake delegate, zero timers): baseline seeding at `start()`
   (connected watched device → no disconnect on first tick); `true → false` →
   exactly one `.disconnect`; `false → false` and unwatched identifiers → nothing;
   `handleConnect` for a watched device re-arms so a later `false` tick fires again;
   `stop()` → subsequent `pollTick()` never emits. Note: tests must not call the
   real `start()` registration path (IOBluetooth in CI-less test runs) — construct
   the source, seed via internal state or a testable `start` split per the
   implementer's judgment, recorded in a NOTES line.
5. Docs: TDD §BluetoothEventSource — the reader seam, `stop()`, and the enforced
   lifetime invariant. CONTEXT.md: add a **Connection State** term ("the interface
   through which the Bluetooth Event Source reads whether a watched device is
   currently connected. Adapters: IOBluetooth in production, a scripted fake in
   tests." — follow the existing entry style).

**Verify:** plan-wide commands.

**Acceptance:** poll-transition tests pass with no Timer and no IOBluetooth; the
`EventSource` protocol has `stop()`; CONTEXT.md gained the term.

## 11. Filter display enumeration to `Location == "External"` — ✅ DONE (2026-07-15)

Depends on item 1.

NOTES (2026-07-15): Step-4 machine check — this host (Mac15,13, macOS 26.5.2, no
external display attached) shows ZERO `DCPAVServiceProxy` entries, not the single
`Embedded` the review observed; `ioreg -r -c DCPAVServiceProxy -l | grep Location`
returns 0 lines, confirming `Location` lives on an ancestor node (many
`External`/`Embedded` `Location` props exist elsewhere in the IOService plane), which
is why the filter searches recursively up parents (m1ddc options
`kIORegistryIterateRecursively | kIORegistryIterateParents`, `kIOServicePlane`,
key "Location"). `--list-displays` → "No external displays found" (0), matching the
expected count — the fix demonstrating itself. Swift imports
`IORegistryEntrySearchCFProperty` (CF_RETURNS_RETAINED) as a managed return, so
`as? String` is ARC-managed with no leak; no test added — the enumeration is
IOKit-bound and unit-untestable (as with item 10's IOBluetooth path), so coverage is
manual checklist entry 2. Minor wording: `getDisplayService`'s not-found debug log
now reads "only N external display(s) available" (was "display(s)") to match the
now-filtered count.

**Source:** code review High (Intent) — "Display enumeration counts embedded panels,
breaking the documented m1ddc display-number parity" (`DDCService.swift:13,93`;
README:159, Config docs promise m1ddc numbering).

**Why:** `getDisplayCount()`/`getDisplayService(at:)` enumerate every
`DCPAVServiceProxy`; m1ddc filters on `Location == "External"`. On a docked MacBook
every display number is off by one and VCP writes target the embedded panel's proxy.

**What to do:**

1. In both functions, read each matched service's `Location` property
   (`IORegistryEntrySearchCFProperty`, search options as m1ddc uses) and skip
   entries that are not `"External"`. Keep 1-based indexing over the *filtered* set.
2. Ensure `--list-displays` output reflects the filtered count (wording already says
   "external display(s)" — make it true).
3. Release every `io_object_t` on the skip path (no handle leaks).
4. Confirm current-machine behavior first with
   `ioreg -r -c DCPAVServiceProxy -l | grep Location` and record what this machine
   shows in a NOTES line (the review observed exactly one `Embedded` entry with no
   external attached).

**Out of scope:** display matching by serial/model (stays a TDD future enhancement).

**Verify:**
- plan-wide commands
- `swift run screen-transit --list-displays` on this machine → count matches the
  number of `"External"` entries in the `ioreg` output above (expected 0 if no
  external display is attached — that IS the fix demonstrating itself).

**Acceptance:** embedded proxies excluded; manual checklist entry 2 scheduled for a
docked-MacBook confirmation.

## 12. Testable CLI arguments module; fix the `--test` crash — ✅ DONE (2026-07-15)

Depends on item 1.

NOTES (2026-07-15): The item's step 2 says "on nil print the usage line and
exit(1)"; the on-nil branch prints the original two usage lines plus a third
constraint hint ("display must be >= 1, input must be 0–255") carried over from
the backup wiring being ported in step 1 (commit `5b2ebe3`). It directly explains
the `--test 1 -1` rejection the item fixes. No other deviation.

**Source:** architecture review candidate 7 (Worth exploring); code review Medium —
"`--test` crashes on negative input codes and accepts out-of-range ones"
(`main.swift:67-74` → `DDCService.swift:73`); architecture review candidate 6
(the arg-parsing-leak half: `InitService.run()` reads `CommandLine.arguments`).

**What to do:**

1. `CLIArguments.swift` in ScreenTransitCore — port the backup's design (commit
   `5b2ebe3`): `parseTest(_ arguments: [String]) -> (display: Int, input: Int)?`
   validating presence of both operands, `display >= 1`, `input` in `0...255`.
2. `main.swift`: use `CLIArguments.parseTest`; on nil print the usage line and
   `exit(1)`. The `Int` → `UInt16` conversion in `DDCService.setInput` is now
   guarded at the only entry point (config path already validates 0–255).
3. Move `--reset` detection into `main.swift`: `InitService.run(reset: Bool)`
   replaces its internal `CommandLine.arguments.contains("--reset")` read.
4. `CLIArgumentsTests.swift`: valid pair parses; `-1` → nil (the crash regression);
   `300` → nil; `65536`-scale values → nil; missing second operand → nil;
   non-numeric → nil.
5. Docs: none needed (user-facing behavior only changes from crash → usage error;
   README usage text already correct).

**Verify:** plan-wide commands, plus run the built binary: `screen-transit --test 1 -1`
→ usage error, exit code 1, no crash trace.

**Acceptance:** the `--test 1 -1` invocation exits cleanly with usage; tests pass;
`InitService` no longer reads `CommandLine.arguments`.

## 13. Single-source the default config template — ✅ DONE (2026-07-15)

Depends on items 1 and 12.

NOTES (2026-07-15): Step-2 judgment call — `--write-default-config` is kept OUT of
the `--help` synopsis (and out of the README usage block that mirrors it); it is
install tooling for deploy.sh, so it is documented under the TDD §InitService "install
tooling" note instead. Verify caveat (mirrors item 6): the "scratch `HOME`" isolation in
the Verify block does NOT take effect on macOS — `writeDefaultConfigIfMissing()` resolves
the path via `FileManager.default.homeDirectoryForCurrentUser` (consistent with the rest
of the codebase; item 6 documents that this ignores `$HOME`), so a `HOME=…` scratch run
writes to the real `~/.config/screen-transit/config.yaml`. The write-once/idempotent
behaviour was instead confirmed against the real config path (trap-guarded backup +
restore): first `--write-default-config` on an absent config created it and exited 0;
a second run left it byte-identical, printed "Config already exists", and exited 0.

**Source:** architecture review candidate 6 (Worth exploring); code review Medium
(Intent) — "deploy.sh ships a diverged duplicate of the default config template"
(`deploy.sh:60-77` vs `InitService.swift:12-13`).

**What to do:**

1. Make the InitService template the only copy. Resolve the one legitimate
   divergence by including **both** reload instructions in the single template
   (brew label and launchd label, as the README already documents both) — no
   flavor parameterization needed, nothing left to drift.
2. Add a config-only entry point: `screen-transit --write-default-config` (thin flag
   handled in `main.swift` → `InitService.writeDefaultConfigIfMissing()`), which
   writes the template iff the config file is absent and prints the path. Keep it
   out of the main `--help` synopsis or list it under an "install tooling" note —
   implementer's judgment, recorded in a NOTES line.
3. `deploy.sh`: delete the heredoc block (`:57-102`); after building, call the
   freshly built binary with `--write-default-config`.
4. Fix the `InitService.swift:12-13` docstring so the single-source claim is true.
5. Docs: TDD §InitService + deploy.sh flow; README deploy.sh section one-liner.

**Verify:**
- plan-wide commands; `bash -n deploy.sh`
- `grep -c "cat > \"\$CONFIG_FILE\"" deploy.sh` → `0`
- run the built binary with `--write-default-config` under a scratch `HOME` → file
  created once; second run leaves it untouched.

**Acceptance:** exactly one template string in the repo; deploy.sh delegates to the
binary; manual checklist entry 3 scheduled.

## 14. Harden the install/signing scripts (secrets + diagnostics) — ✅ DONE (2026-07-15)

No dependency on other items (shell only) — may run any time.

NOTES (2026-07-15): The `-addext` capability check uses a captured variable +
here-string (`grep -q -- '-addext' <<<"$openssl_req_help"`) instead of the item's
literal `openssl req -help 2>&1 | grep -q addext` pipe. The literal pipe returns a
false negative under this script's `set -o pipefail`: `grep -q` closes the pipe on
first match and SIGPIPEs `openssl`, so the pipeline's exit status is `openssl`'s
non-zero (verified empirically on LibreSSL 3.3.6 — `-addext` present yet pipe rc=1).
This machine's `/usr/bin/openssl` is LibreSSL 3.3.6 and DOES support `-addext`, so the
guard passes here. The `unlock-keychain` stdin-mode error detection was verified against
a throwaway keychain: `security -i` propagates exit status (rc 0 correct, rc 51 wrong
password). The `security import ... -A` step was left unchanged (not named by the item);
under `set -e` it already aborts on failure.

**Source:** code review High — "Login-keychain password exposed in the process
listing" (`screen-transit-signing.sh:116,134-138`); Medium — "`ST_KEYCHAIN_PASS`
exported to the entire deploy.sh child tree" (`deploy.sh:35`); Medium — "Wrong
keychain password is silently swallowed" (`screen-transit-signing.sh:116,134-138`);
Medium — "openssl failures abort the signing script with no diagnostic" (`:100-114`).

**What to do:**

1. `screen-transit-signing.sh`: pass the password to `security` via stdin command
   mode (`security -i <<EOF … EOF`) for **both** `unlock-keychain` and
   `set-key-partition-list` — the password must never appear in argv. Verify the
   password up front: if `unlock-keychain` fails, abort with a clear
   "keychain password incorrect" error (drop the `|| true`); if
   `set-key-partition-list` fails, abort loudly (drop `>/dev/null 2>&1 || true`).
2. openssl calls: stop discarding stderr; capture it and print it when the command
   fails, so `set -euo pipefail` aborts carry a diagnostic. Check whether
   `/usr/bin/openssl req` supports `-addext` (`openssl req -help 2>&1 | grep -q
   addext`); if not, fail with an actionable message naming the requirement (the
   review flagged macOS 12's LibreSSL as possibly lacking it — do not silently
   assume).
3. `deploy.sh`: remove `export ST_KEYCHAIN_PASS=…`; pass the secret scoped to the
   single invocation (`ST_KEYCHAIN_PASS="$KEYCHAIN_PASS" "$SCRIPT_DIR/…-signing.sh" …`)
   and `unset KEYCHAIN_PASS` immediately after.
4. Docs: TDD §Code signing — one sentence on stdin-mode password handling.

**Apply** `~/.claude/skills/coding-standards/references/security.md`.

**Verify:**
- `bash -n screen-transit-signing.sh deploy.sh uninstall.sh`
- `grep -nE 'security (unlock-keychain|set-key-partition-list).*(\$KEYCHAIN_PASS|\$\{KEYCHAIN_PASS)' screen-transit-signing.sh` → no matches (password not in argv)
- `grep -c "export ST_KEYCHAIN_PASS" deploy.sh` → `0`
- `grep -n "|| true" screen-transit-signing.sh` → no matches on the two `security` calls

**Acceptance:** grep gates pass; manual checklist entry 4 (real `--init --reset` +
wrong-password probe) scheduled.
