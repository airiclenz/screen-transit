#!/usr/bin/env bash
# release_test.sh — tests for scripts/release.sh and .github/scripts/version-bump.sh.
#
# Runs against throwaway git repositories under a temporary directory, with a stub `gh` on PATH
# so no test reaches GitHub. Usage: scripts/release_test.sh (exits 1 when a test fails).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RELEASE_SH="$SCRIPT_DIR/release.sh"
VERSION_BUMP_SH="$REPO_ROOT/.github/scripts/version-bump.sh"

# shellcheck source=scripts/release.sh
. "$RELEASE_SH"

TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/release-test.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

PASSED=0
FAILED=0
CURRENT=""

# ---------------------------------------------------------------------------------------------
# Assertions
# ---------------------------------------------------------------------------------------------

test_case() {
  CURRENT="$1"
}

pass() {
  PASSED=$((PASSED + 1))
}

fail_test() {
  FAILED=$((FAILED + 1))
  printf 'FAIL  %s: %s\n' "$CURRENT" "$*"
}

assert_eq() {
  if [ "$1" = "$2" ]; then pass; else fail_test "$3: want '$2', got '$1'"; fi
}

assert_contains() {
  case "$1" in
    *"$2"*) pass ;;
    *) fail_test "$3: want text containing '$2', got '$1'" ;;
  esac
}

# ---------------------------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------------------------

# make_stub_gh puts a `gh` on PATH that answers from STUB_* variables:
#   STUB_LATEST        "tag published-at" of the latest release; unset means none
#   STUB_GREEN         space-separated commits with a successful ci.yml run
#   STUB_RELEASES      space-separated tags that have a published release
make_stub_gh() {
  mkdir -p "$TEST_ROOT/bin"
  cat > "$TEST_ROOT/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "api repos/airiclenz/screen-transit/releases/latest")
    if [ -n "${STUB_LATEST:-}" ]; then echo "$STUB_LATEST"; exit 0; fi
    echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
  "run list")
    commit=""
    while [ $# -gt 0 ]; do [ "$1" = --commit ] && commit="$2"; shift; done
    case " ${STUB_GREEN:-} " in *" $commit "*) echo 1 ;; *) echo 0 ;; esac
    exit 0 ;;
  "release view")
    case " ${STUB_RELEASES:-} " in *" $3 "*) echo false; exit 0 ;; esac
    echo "release not found" >&2; exit 1 ;;
esac
echo "stub gh: unexpected call: $*" >&2
exit 1
STUB
  chmod +x "$TEST_ROOT/bin/gh"
  PATH="$TEST_ROOT/bin:$PATH"
}

# make_repo creates a bare origin and a clone at $TEST_ROOT/$1/work with one commit on main
# holding VERSION ($2), a CHANGELOG.md and a source file, pushed to origin. It cds into the clone.
make_repo() {
  local dir="$TEST_ROOT/$1"
  mkdir -p "$dir"
  git init --quiet --bare --initial-branch=main "$dir/origin.git"
  git init --quiet --initial-branch=main "$dir/work"
  cd "$dir/work"
  git remote add origin "$dir/origin.git"
  printf '%s\n' "$2" > VERSION
  printf '# Changelog\n\n## [Unreleased]\n\n### Fixed\n\n- A fix.\n\n## [0.1.0] - 2026-01-01\n\n### Added\n\n- First.\n' > CHANGELOG.md
  printf 'print("hello")\n' > main.swift
  git add . && git commit --quiet -m "feat: first"
  git push --quiet origin main
}

# ---------------------------------------------------------------------------------------------
# Pure helpers
# ---------------------------------------------------------------------------------------------

test_case "normalize_version"
assert_eq "$(normalize_version 1.2.3)" "v1.2.3" "bare version"
assert_eq "$(normalize_version v0.10.0)" "v0.10.0" "v version"
for bad in "1.2" "v1.2.3-rc1" "01.2.3" "v1.2.3.4" "" "x1.2.3"; do
  if normalize_version "$bad" > /dev/null; then fail_test "accepted '$bad'"; else pass; fi
done

test_case "version_compare"
assert_eq "$(version_compare v0.5.0 v0.5.0)" "0" "equal"
assert_eq "$(version_compare v0.5.1 v0.5.0)" "1" "patch above"
assert_eq "$(version_compare v0.10.0 v0.9.9)" "1" "numeric, not text, minor"
assert_eq "$(version_compare v0.9.9 v1.0.0)" "-1" "major below"

test_case "highest_release_tag"
assert_eq "$(printf 'v0.4.7\nv0.10.0\nv0.9.1\nnot-a-tag\nv1.0.0-rc1\n0.11.0\n' | highest_release_tag)" "v0.10.0" "skips malformed tags"
assert_eq "$(printf '' | highest_release_tag)" "" "no tags"

test_case "only_release_paths"
if only_release_paths "$(printf 'CHANGELOG.md\nVERSION')"; then pass; else fail_test "CHANGELOG.md and VERSION"; fi
if only_release_paths "$(printf 'VERSION\nmain.swift')"; then fail_test "a source file passed"; else pass; fi
if only_release_paths ""; then fail_test "an empty change passed"; else pass; fi

test_case "rollup_changelog"
mkdir -p "$TEST_ROOT/changelog"
printf '# Changelog\n\nIntro.\n\n## [Unreleased]\n\n### Fixed\n\n- A fix.\n\n## [0.5.0] - 2026-07-17\n\n- Old.\n' > "$TEST_ROOT/changelog/ok.md"
assert_eq "$(rollup_changelog "$TEST_ROOT/changelog/ok.md" 0.5.1 2026-12-09)" \
  "$(printf '# Changelog\n\nIntro.\n\n## [Unreleased]\n\n## [0.5.1] - 2026-12-09\n\n### Fixed\n\n- A fix.\n\n## [0.5.0] - 2026-07-17\n\n- Old.')" \
  "rolls the entries under a new heading"
printf '# Changelog\n\n## [Unreleased]\n\n### Fixed\n\n## [0.5.0] - 2026-07-17\n\n- Old.\n' > "$TEST_ROOT/changelog/empty.md"
out="$(rollup_changelog "$TEST_ROOT/changelog/empty.md" 0.5.1 2026-12-09 2>&1)" && fail_test "empty Unreleased passed" || pass
assert_contains "$out" "no bullet under ## [Unreleased]" "empty Unreleased"
printf '# Changelog\n\n## [0.5.0] - 2026-07-17\n\n- Old.\n' > "$TEST_ROOT/changelog/none.md"
out="$(rollup_changelog "$TEST_ROOT/changelog/none.md" 0.5.1 2026-12-09 2>&1)" && fail_test "no Unreleased passed" || pass
assert_contains "$out" "has no ## [Unreleased] heading" "no Unreleased"
out="$(rollup_changelog "$TEST_ROOT/changelog/ok.md" 0.5.0 2026-12-09 2>&1)" && fail_test "existing heading passed" || pass
assert_contains "$out" "already has a ## [0.5.0] heading" "existing heading"

test_case "formula helpers"
cat > "$TEST_ROOT/formula.rb" <<'RUBY'
class ScreenTransit < Formula
  desc "Bluetooth-triggered monitor input switcher for macOS"
  url "https://github.com/airiclenz/screen-transit/archive/refs/tags/v0.5.0.tar.gz"
  sha256 "6ac4130e552d453d0d4363e83ccaaca84ccf6ac5bb155a9940d13b573321c62e"
  license "MIT"

  service do
    run [opt_bin/"screen-transit"]
  end
end
RUBY
formula="$(cat "$TEST_ROOT/formula.rb")"
assert_eq "$(formula_pinned_version "$formula")" "0.5.0" "pinned version"
assert_eq "$(formula_sha256 "$formula")" "6ac4130e552d453d0d4363e83ccaaca84ccf6ac5bb155a9940d13b573321c62e" "pinned sha256"
updated="$(update_formula "$TEST_ROOT/formula.rb" "$(tarball_url v0.5.1)" "abc123")"
assert_eq "$(formula_pinned_version "$updated")" "0.5.1" "updated version"
assert_eq "$(formula_sha256 "$updated")" "abc123" "updated sha256"
assert_eq "$(diff <(printf '%s\n' "$formula") <(printf '%s\n' "$updated") | grep -c '^>')" "2" "only two lines change"
printf 'class X < Formula\nend\n' > "$TEST_ROOT/bare.rb"
if update_formula "$TEST_ROOT/bare.rb" x y > /dev/null; then fail_test "formula without url passed"; else pass; fi

# ---------------------------------------------------------------------------------------------
# Gate, prepare and status against throwaway repositories
# ---------------------------------------------------------------------------------------------

make_stub_gh

test_case "check_gate: pushed, clean, green"
make_repo gate-ok 0.1.0
head="$(git rev-parse HEAD)"
STUB_GREEN="$head" check_gate
assert_eq "$GATE_OK" "true" "gate ok"
assert_eq "$GATE_COMMIT" "$head" "gate commit is HEAD"

test_case "check_gate: peels the release commits"
printf '0.2.0\n' > VERSION && git commit --quiet -am "chore(version): bump version to v0.2.0"
STUB_GREEN="$head" check_gate
assert_eq "$GATE_COMMIT" "$head" "gate commit skips the VERSION bump"
assert_eq "$GATE_OK" "true" "an unpushed bump on a green, pushed gate commit clears"

test_case "check_gate: unpushed work and no CI"
printf 'print("more")\n' >> main.swift && git commit --quiet -am "feat: more"
STUB_GREEN="" check_gate
assert_eq "$GATE_OK" "false" "gate blocked"
assert_contains "$GATE_FAILURES" "is not on origin/main: push it first" "unpushed gate commit"
assert_contains "$GATE_FAILURES" "ci.yml has no successful run for" "no green run"

test_case "check_gate: dirty tree and origin ahead"
make_repo gate-behind 0.1.0
git clone --quiet "$TEST_ROOT/gate-behind/origin.git" "$TEST_ROOT/gate-behind/other"
(cd "$TEST_ROOT/gate-behind/other" && echo x >> main.swift && git commit --quiet -am "fix: x" && git push --quiet origin main)
echo dirty >> main.swift
STUB_GREEN="$(git rev-parse HEAD)" check_gate
assert_contains "$GATE_FAILURES" "the working tree is not clean" "dirty tree"
assert_contains "$GATE_FAILURES" "origin/main has commits HEAD does not: pull first" "origin ahead"

test_case "prepare: two local commits"
make_repo prepare 0.1.0
git tag v0.1.0
out="$(cmd_prepare v0.2.0 2>&1)" || fail_test "prepare refused: $out"
assert_eq "$(git log -2 --format=%s | tr '\n' '|')" "chore(version): bump version to v0.2.0|chore(release): cut v0.2.0|" "commit subjects"
assert_eq "$(cat VERSION)" "0.2.0" "VERSION is bare"
assert_contains "$(cat CHANGELOG.md)" "## [Unreleased]

## [0.2.0] - $(date +%F)

### Fixed

- A fix." "CHANGELOG rolled up"
assert_eq "$(git rev-list --count origin/main..HEAD)" "2" "nothing pushed"

test_case "prepare: refusals write nothing"
before="$(git rev-parse HEAD)"
out="$(cmd_prepare v0.2.0 2>&1)" && fail_test "prepared the same version twice" || pass
assert_contains "$out" "VERSION already reads 0.2.0, an unpushed version bump: cut the next patch, v0.2.1, instead" "VERSION already bumped"
assert_contains "$out" "already has a ## [0.2.0] heading" "version already in the changelog"
out="$(cmd_prepare v0.3.0 2>&1)" && fail_test "prepared with nothing under Unreleased" || pass
assert_contains "$out" "no bullet under ## [Unreleased]" "nothing to release"
out="$(cmd_prepare v0.0.9 2>&1)" && fail_test "prepared a version below the tag" || pass
assert_contains "$out" "v0.0.9 is not above the highest release tag v0.1.0" "below the highest tag"
assert_eq "$(git rev-parse HEAD)" "$before" "no commit made"

test_case "status --json: no release published yet"
make_repo status 0.1.0
out="$(STUB_GREEN="$(git rev-parse HEAD)" cmd_status --json 2> /dev/null)" || true
assert_eq "$(printf '%s' "$out" | jq -r '.baseline.range')" "HEAD" "whole history"
assert_eq "$(printf '%s' "$out" | jq -r '.baseline.commits')" "1" "commit count"
assert_eq "$(printf '%s' "$out" | jq -r '.gate.ok')" "true" "gate ok"
assert_eq "$(printf '%s' "$out" | jq -r '.version')" "v0.1.0" "version from VERSION"
assert_eq "$(printf '%s' "$out" | jq -r '.steps[0].name + "=" + .steps[0].state')" "tag=pending" "tag step probed"
assert_eq "$(printf '%s' "$out" | tail -n 1)" "}" "JSON ends with a closing brace on its own line"

test_case "status --json: VERSION at the baseline is not probed"
git tag v0.1.0 && git push --quiet origin v0.1.0
out="$(STUB_LATEST="v0.1.0 2026-01-01T00:00:00Z" STUB_GREEN="$(git rev-parse HEAD)" cmd_status --json 2> /dev/null)" || true
assert_eq "$(printf '%s' "$out" | jq -r '.baseline.tag + " " + .baseline.range')" "v0.1.0 v0.1.0..HEAD" "baseline"
assert_eq "$(printf '%s' "$out" | jq -r '.steps | length')" "0" "no steps probed"
assert_eq "$(printf '%s' "$out" | jq -r '.highestTag')" "v0.1.0" "highest tag"

test_case "probe_tag: lightweight and annotated"
probe_tag v0.1.0
assert_eq "$(step_state tag)" "unknown" "lightweight tag is not a release tag"
git tag -a -m v0.1.1 v0.1.1 && git push --quiet origin v0.1.1
probe_tag v0.1.1
assert_eq "$(step_state tag)" "done" "annotated tag"
probe_tag v0.9.9
assert_eq "$(step_state tag)" "pending" "missing tag"

# ---------------------------------------------------------------------------------------------
# version-bump.sh (the CI tagger's decision)
# ---------------------------------------------------------------------------------------------

test_case "version-bump.sh"
make_repo bump 0.1.0
first="$(git rev-parse HEAD)"
printf '0.2.0\n' > VERSION && git commit --quiet -am "chore(version): bump version to v0.2.0"
bump="$(git rev-parse HEAD)"
echo x >> main.swift && git commit --quiet -am "fix: after"
out="$(GITHUB_OUTPUT='' "$VERSION_BUMP_SH" "$first" "$(git rev-parse HEAD)")"
assert_eq "$out" "bumps=$bump=v0.2.0" "tags the bump commit, not the push head"
printf 'v0.3.0\n' > VERSION && git commit --quiet -am "bad bump"
out="$(GITHUB_OUTPUT='' "$VERSION_BUMP_SH" "$bump" "$(git rev-parse HEAD)" 2>&1)" && fail_test "accepted a v-prefixed VERSION" || pass
assert_contains "$out" "not a bare X.Y.Z value" "refuses a v-prefixed VERSION"

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
