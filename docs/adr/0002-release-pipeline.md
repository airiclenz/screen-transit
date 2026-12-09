# Releases run through scripts/release.sh, the CI tagger and two skills

A release is cut the same way capcom and apogee cut theirs, sized for one
channel. The judgment — what shipped, how to word it, which version — belongs
to two agent skills (`.agents/skills/release-notes-screen-transit/` and
`.agents/skills/release-screen-transit/`, with Claude Code pointers under
`.claude/skills/`). Every step that must be the same each time belongs to
`scripts/release.sh`: `status` checks the gate and probes each publish step,
`prepare` makes the two local release commits (`chore(release): cut vX.Y.Z`
rolls `## [Unreleased]` in `CHANGELOG.md` under a dated heading, then
`chore(version): bump version to vX.Y.Z` writes the bare `X.Y.Z` to `VERSION`),
and `publish` converges the steps tag → release → homebrew → smoke, skipping
each one already done, so a failed run is resumed by running it again.

The tag is never made by hand or by the script: `tag-on-version-bump.yml`
creates the annotated `vX.Y.Z` tag on the commit that changed `VERSION` when it
reaches `main`, and `publish` waits for it. The gate requires a clean tree, the
gate commit (HEAD past its CHANGELOG/VERSION-only commits) on `origin/main`,
and a successful `ci.yml` run for it.

The script is Bash, not Swift or Go: the package must stay a plain
`swift build` for the Homebrew formula, and a release tool target would be
built on every user's install. It is written for the Bash 3.2 that ships with
macOS and is tested by `scripts/release_test.sh` in CI.

## Consequences

- The only channel is the Homebrew formula in `airiclenz/homebrew-tap`. It
  builds from the GitHub source tarball of the tag, so a release has no binary
  assets; `publish` changes only the formula's `url` and `sha256` lines and
  leaves its install, `post_install`, service and caveats blocks to be edited
  by hand.
- Tags before v0.5.0 (and v0.5.0 itself) are lightweight; from the next
  release on every release tag is annotated. `status` only probes versions
  above the latest published release, so the old tags are never judged.
- A release needs a bullet under `## [Unreleased]`: a change a user would
  notice adds one in the same commit, or `prepare` refuses to cut.
