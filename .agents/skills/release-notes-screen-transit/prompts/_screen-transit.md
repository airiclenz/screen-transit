# screen-transit facts — the repository this run describes

A shared include, verified against the tree when the skill was written. Read it
after `_shared.md`; when the tree contradicts a line here, trust the tree and
say so on your `FLAG` line.

## The baseline (`BASELINE`) and the diff base

The file is JSON. Use `baseline.tag` (the last **published** GitHub release,
e.g. `v0.5.0`), `baseline.published` (its publish time), `baseline.range`
(`<tag>..HEAD`) and `baseline.commits`. Ignore `gate`, `steps` and
`highestTag`. `version` is the checkout's `VERSION` file with a `v` in front;
it is never the release's number — that is the dispatch's `VERSION:` key,
`unreleased` when absent.

**No published release yet.** Then `baseline.tag` and `baseline.published` are
`""` and `baseline.range` is `HEAD`: the baseline is the **whole history**.
This is a normal state, never a reason to stop. In it:

- **The log range** is `baseline.range` either way: `git log HEAD` lists every
  commit when there is no tag.
- **The diff base** is `baseline.tag`, or with no tag the root commit the
  dispatch passes as `ROOT:` (from `git rev-list --max-parents=0 HEAD`).
  Every `git diff <diff base>` compares that commit with the working tree;
  `git diff <diff base> HEAD` covers the committed range alone.
- Where a prompt writes `<baseline.tag>` into a heading or title, write
  `the first commit` instead.

## Changelog

- File: `CHANGELOG.md`, in the [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
  shape. Unreleased heading, literally: `## [Unreleased]`.
- Release heading shape: `## [X.Y.Z] - YYYY-MM-DD` (no `v`, a hyphen), e.g.
  `## [0.5.0] - 2026-07-17`. Entries collect under `[Unreleased]` until a
  release cut rolls them under a new heading.
- Under each heading the entries are grouped into `### Added`, `### Changed`
  and `### Fixed` subsections (`### Deprecated`, `### Removed` and
  `### Security` are read the same way when present).
- An entry is one `- ` bullet: plain prose naming flags, config keys and files
  in backticks. There is no bold lead.
- The file starts at 0.5.0. Releases before it exist only as GitHub release
  notes; the baseline is never older than 0.5.0, so this does not matter.

## Commit conventions

Conventional commits, `type(scope): subject` — types `feat`, `fix`, `docs`,
`ci`, `build`, `refactor`, `test`, `chore`; scopes are area names (`config`,
`ddc`, `logger`, `orchestrator`, `signing`, `release`, …), often left out.
Commits before 0.5.0 use plain sentences (`Fix DDC switching, …`,
`Bump version to 0.4.7`). Bookkeeping that ships nothing: `chore(plans)`,
`docs(plans)`, `docs(plan)`, `chore(issues)`, `chore(release)`,
`chore(version)`, `Bump version to …`, and any commit touching only
`.capcom/issues/`, `.capcom/knowledge/`, `.agents/`, `.claude/`,
`docs/plans/`, `docs/reviews/` or `docs/handoffs/`. Ticket ids are capcom
issue ids: the slug of a file under `.capcom/issues/`, with no prefix. No AI
attribution trailers. Plans live in `docs/plans/`, decision records in
`docs/adr/`.

## User surfaces — where a change becomes visible

| Surface | Paths |
|---|---|
| CLI flags & subcommands | `sources/screen-transit/main.swift` (the `--help` text and every `--flag` branch), `sources/screen-transit-core/CLIArguments.swift` |
| Config keys, defaults & validation | `sources/screen-transit-core/Config.swift` (the YAML parser and validation), `sources/screen-transit-core/InitService.swift` (the default config template that `--init` and `--write-default-config` write) |
| Switching behaviour | `sources/screen-transit-core/SwitchOrchestrator.swift`, `sources/screen-transit-core/BluetoothEventSource.swift`, `sources/screen-transit-core/DDCService.swift`, `sources/screen-transit-core/DDCPacket.swift` |
| Setup & diagnostics | `sources/screen-transit-core/InitService.swift` (`--init`), `sources/screen-transit-core/DoctorService.swift` (`--doctor`), `screen-transit-signing.sh` (the self-signed code signing) |
| Install & service | `deploy.sh`, `uninstall.sh`, `build.sh`, `launchd/`, `Package.swift` (platforms, linked frameworks) |
| Docs | `README.md`, `screen-transit.TDD.md` |
| Emitted strings | `sources/screen-transit/main.swift` and `sources/screen-transit-core/*.swift` user messages, log lines (`Logger.swift`) and errors |

The Homebrew formula lives in another repository (`airiclenz/homebrew-tap`,
`Formula/screen-transit.rb`) and is not a surface of this run.
`.github/workflows/`, `scripts/` and `VERSION` are release machinery, not
surfaces.
