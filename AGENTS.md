# screen-transit

Bluetooth-triggered monitor input switcher for macOS (Apple Silicon): a Swift CLI daemon
that switches an external display's input over DDC/CI when a Bluetooth device connects or
disconnects.

- **Knowledge:** the project's rules, traps and decisions are capcom Notes (see the block
  below). Before a change, read the Notes for the area you touch: `capcom know tree`, then
  `capcom know show <id>`. Domain terms: `capcom know show domain-language`.
- **Work:** Issues live in capcom too; there is no other tracker.
- **Docs:** `README.md` (install, config, usage), `screen-transit.TDD.md` (architecture
  overview), `docs/adr/` (decision records).
- **Build:** `swift build`. **Test:** `swift test`; with only the Command Line Tools
  installed, run it as `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (Note `swift-test-xctest`).
- **Release:** the `release-screen-transit` skill (`.agents/skills/`); never tag by hand.

<!-- BEGIN CAPCOM -->
<!-- Managed by capcom: run "capcom agents" to refresh. Edits inside these markers are overwritten. -->
## Issues and knowledge: capcom

capcom is the issue register of record for this repository. Issues and Knowledge Notes are
markdown files under `.capcom/`, versioned with the code; track work there and nowhere else.

Without a `capcom` binary, install it from https://github.com/airiclenz/capcom#install.

- `capcom next`: the most urgent ready issue, in full
- `capcom ready`: the issues ready to work on, most urgent first
- `capcom show <id>`: one issue in full, with what blocks it; `capcom show <id> --section acceptance` reads one section
- `capcom context <id>`: the issue with its deps, plan and the Notes that apply; run it before you start
- `capcom start <id>`: claim it and take the Tree lock before you start
- `capcom log <id> <text>`: note progress as work lands
- `capcom close <id> --reason <text>`: close an issue; it names the issues this made ready
- `capcom finish <id> --reason <text>`: close it and free the Tree lock; it names the issue to work on next
- `capcom reopen <id> --reason <text>`: undo a close
- `capcom create --id <slug> --title <title> [--dep <id>]`: file a new issue
- `capcom apply <file>`: file a linked set of issues in one call, all or none
- `capcom dep add <id> <dep-id>`: make an issue wait for another; `capcom dep list <id>` shows both sides
- `capcom list <id>...`: the status of several issues in one call; `not found` means the id is free
- `capcom list --tree --depth 2`: the outline of the issues
- `capcom search <word>... --excerpt`: find issues by words in the id, title or body
- `capcom know tree`: the outline of the Knowledge tree; `capcom know show <id>...` reads one Note or several in one call
- `capcom know search <word>... --excerpt`: find Notes by words in the id, title or body

Each command's flags are in `capcom <cmd> --help`.

An issue's body says what is wrong or wanted, why, and how to tell it is done (`## Acceptance`),
readable on its own; a plan says how and in what order.

Where things are: an issue is `.capcom/issues/<id>.md`, and its children sit in the directory
`.capcom/issues/<id>/` beside it; Notes follow the same shape under `.capcom/knowledge/`.
Prefer capcom commands: a capcom write is already validated, so `capcom check` is for after a
hand edit or a merge.

A standing issue (`standing: true` in its file) only groups its children: never claim or close it.

Tree lock: before a change that spans several files or commits, it is recommended to claim this
worktree with `capcom lock acquire --purpose <text>`. capcom keeps the Lock token for the session:
running the same acquire again resumes the lock after a restart or compaction and prints the token
again (or pass `--token <token>`).
`capcom start <id>` takes the lock for an issue, and running the same start again resumes it too.
Every capcom write you make under the lock renews it, so run `capcom lock touch` only when work
outlasts the lock's TTL (two hours by default) without one, and `capcom lock release` when done; in
the session that holds the lock neither needs a token. When `capcom lock check` exits 3, another
session holds this worktree: ask the user before editing it. The lock is signalled, not enforced: a
capcom write is never refused, and your own writes under your lock are silent. A write that warns,
naming the holder, means another session holds this worktree: ask the user before writing more.

Knowledge tree, top level:

- `baseline`: Before your first change in a session: rules for every repository on secrets, destructive and outward actions, guards, untrusted text, dependencies and done
- `config-and-logs`: Before changing the config loader, daemon start-up or logging: read the child Notes
- `ddc-switching`: Before changing how displays are found or switched over DDC/CI: read the child Notes
- `domain-language`: Before naming anything in code, docs, Issues or Notes: the domain terms (Rule, Trigger, Event Source, Delay Window, ...)
- `event-handling`: Before changing Bluetooth events or switch scheduling: read the child Notes
- `install-signing`: Before changing install scripts, code signing or the keychain steps: read the child Notes
- `release-versioning`: Before bumping the version or cutting a release: read the child Notes and the release skill
- `testing`: Before writing or running tests, or calling a change done: read the child Notes
<!-- END CAPCOM -->
