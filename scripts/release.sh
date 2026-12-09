#!/usr/bin/env bash
# release.sh — the deterministic half of a screen-transit release.
#
#   scripts/release.sh status  [vX.Y.Z] [--json]
#   scripts/release.sh prepare vX.Y.Z
#   scripts/release.sh publish vX.Y.Z --notes-file F [--dry-run] [--tag-timeout SECONDS]
#   scripts/release.sh smoke   vX.Y.Z
#
# The release skills (.agents/skills/release-screen-transit and
# .agents/skills/release-notes-screen-transit) do the judgment and the asking; this script
# does every step that must be the same each time. Why it is shaped this way:
# docs/adr/0002-release-pipeline.md.
#
# VERSION holds a bare X.Y.Z; the release tag is `v` + VERSION. A bare X.Y.Z argument reads
# as vX.Y.Z. The tag is made by CI (.github/workflows/tag-on-version-bump.yml), never here.
#
# Needs git, an authenticated gh, jq, curl and shasum. It never prompts and never reads stdin.
# Written for the Bash 3.2 that ships with macOS: no associative arrays, no mapfile.

set -euo pipefail

REMOTE="origin"
MAIN_BRANCH="main"
REMOTE_MAIN="$REMOTE/$MAIN_BRANCH"
CI_WORKFLOW="ci.yml"
PROJECT_REPO="airiclenz/screen-transit"
TAP_REPO="airiclenz/homebrew-tap"
FORMULA_PATH="Formula/screen-transit.rb"
BINARY_NAME="screen-transit"
CHANGELOG_FILE="CHANGELOG.md"
VERSION_FILE="VERSION"
UNRELEASED_HEADING="## [Unreleased]"
PUBLISH_STEPS="tag release homebrew smoke"
DEFAULT_TAG_TIMEOUT=600
TAG_POLL_INTERVAL="${RELEASE_TAG_POLL_INTERVAL:-10}"
MAX_TAG_PROBE_FAILURES=3
SHORT_SHA_SIZE=12

# ---------------------------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------------------------

# err prints one message to stderr, prefixed with the script's name.
err() {
  printf 'release.sh: %s\n' "$*" >&2
}

# one_line folds a command's output into one line for a report row.
one_line() {
  printf '%s' "$1" | tr '\n' ' ' | sed 's/[[:space:]]*$//'
}

# short_sha prints the first SHORT_SHA_SIZE characters of a commit id.
short_sha() {
  printf '%s\n' "${1:0:$SHORT_SHA_SIZE}"
}

# append_line prints the list $1 with the line $2 added at its end.
append_line() {
  if [ -z "$1" ]; then printf '%s' "$2"; else printf '%s\n%s' "$1" "$2"; fi
}

# is_not_found succeeds when a gh error message reports a missing resource.
is_not_found() {
  case "$1" in
    *"(HTTP 404)"* | *"HTTP 404:"* | *"release not found"*) return 0 ;;
  esac
  return 1
}

# ---------------------------------------------------------------------------------------------
# Versions
# ---------------------------------------------------------------------------------------------

# normalize_version prints vX.Y.Z for a vX.Y.Z or bare X.Y.Z argument and fails for anything
# else (a leading zero, a pre-release suffix, a missing part).
normalize_version() {
  local pattern='^v?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
  if [[ "$1" =~ $pattern ]]; then
    printf 'v%s.%s.%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
    return 0
  fi
  return 1
}

# version_compare prints -1, 0 or 1 as version $1 is below, equal to or above version $2.
# Both must already be well formed.
version_compare() {
  local a1 a2 a3 b1 b2 b3 pair
  IFS=. read -r a1 a2 a3 <<< "${1#v}"
  IFS=. read -r b1 b2 b3 <<< "${2#v}"
  for pair in "$a1 $b1" "$a2 $b2" "$a3 $b3"; do
    # shellcheck disable=SC2086 # the split into two numbers is the point
    set -- $pair
    if (($1 < $2)); then echo -1 && return 0; fi
    if (($1 > $2)); then echo 1 && return 0; fi
  done
  echo 0
}

# highest_release_tag reads tag names on stdin and prints the highest vX.Y.Z among them, or
# nothing when none is well formed.
highest_release_tag() {
  local tag highest=""
  while IFS= read -r tag; do
    [ "$(normalize_version "$tag" || true)" = "$tag" ] || continue
    if [ -z "$highest" ] || [ "$(version_compare "$tag" "$highest")" = 1 ]; then
      highest="$tag"
    fi
  done
  printf '%s\n' "$highest"
}

# ---------------------------------------------------------------------------------------------
# Git and CI
# ---------------------------------------------------------------------------------------------

# fetch_main fetches origin's main and its tags.
fetch_main() {
  git fetch --quiet --tags "$REMOTE" "+refs/heads/$MAIN_BRANCH:refs/remotes/$REMOTE_MAIN"
}

# ancestor_state prints yes, no or error as commit $1 is, is not, or could not be checked to be
# an ancestor of $2.
ancestor_state() {
  local rc=0
  git merge-base --is-ancestor "$1" "$2" > /dev/null 2>&1 || rc=$?
  case "$rc" in
    0) echo yes ;;
    1) echo no ;;
    *) echo error ;;
  esac
}

# only_release_paths succeeds when the newline list $1 is not empty and holds nothing but
# CHANGELOG.md and VERSION: the paths a release cut's own commits touch.
only_release_paths() {
  local path
  [ -n "$1" ] || return 1
  while IFS= read -r path; do
    case "$path" in
      "$CHANGELOG_FILE" | "$VERSION_FILE") ;;
      *) return 1 ;;
    esac
  done <<< "$1"
}

# peel_release_commits walks back from commit $1 past every commit that touches only
# CHANGELOG.md and VERSION. It sets PEEL_GATE (the first commit that touches anything else, or
# a merge or root commit) and PEELED (the commits walked past, newest first). It fails with
# PEEL_ERROR set when git cannot answer.
peel_release_commits() {
  local commit="$1" parents parent changed
  PEEL_GATE="" PEELED="" PEEL_ERROR=""
  while :; do
    if ! parents="$(git rev-list --parents -n 1 "$commit" 2>&1)"; then
      PEEL_ERROR="read the parents of $(short_sha "$commit"): $(one_line "$parents")"
      return 1
    fi
    # shellcheck disable=SC2086 # the commit followed by its parents, one word each
    set -- $parents
    if [ $# -ne 2 ]; then
      PEEL_GATE="$commit"
      return 0
    fi
    parent="$2"
    if ! changed="$(git diff --name-only "$parent" "$commit" 2>&1)"; then
      PEEL_ERROR="list the paths $(short_sha "$commit") changes: $(one_line "$changed")"
      return 1
    fi
    if ! only_release_paths "$changed"; then
      PEEL_GATE="$commit"
      return 0
    fi
    PEELED="${PEELED:+$PEELED }$commit"
    commit="$parent"
  done
}

# has_green_run succeeds when ci.yml has a successful run for commit $1. It fails with
# GREEN_ERROR set when gh cannot answer, and with GREEN_ERROR empty when there is no such run.
has_green_run() {
  local out
  GREEN_ERROR=""
  if ! out="$(gh run list --workflow "$CI_WORKFLOW" --commit "$1" --status success \
    --limit 1 --json databaseId --jq length 2>&1)"; then
    # No ci.yml on the default branch yet is no successful run, not a failure to read one.
    is_not_found "$out" && return 1
    GREEN_ERROR="could not read the $CI_WORKFLOW runs for $(short_sha "$1"): $(one_line "$out")"
    return 1
  fi
  [ "$out" != 0 ]
}

# check_green_run succeeds when ci.yml has a successful run for the gate commit $1 or for one of
# the peeled commits $2 that origin/main already holds. It fails with GREEN_ERROR set.
check_green_run() {
  local candidates="$1" commit names=""
  for commit in $2; do
    if [ "$(ancestor_state "$commit" "$REMOTE_MAIN")" = yes ]; then
      candidates="$candidates $commit"
    fi
  done
  for commit in $candidates; do
    if has_green_run "$commit"; then
      return 0
    fi
    [ -z "$GREEN_ERROR" ] || return 1
    names="${names:+$names or }$(short_sha "$commit")"
  done
  GREEN_ERROR="$CI_WORKFLOW has no successful run for $names"
  return 1
}

# gate_fail adds one line to GATE_FAILURES.
gate_fail() {
  GATE_FAILURES="$(append_line "$GATE_FAILURES" "$*")"
}

# finish_gate sets GATE_OK from GATE_FAILURES.
finish_gate() {
  if [ -z "$GATE_FAILURES" ]; then GATE_OK=true; else GATE_OK=false; fi
}

# check_gate checks the release gate: a fetch of origin, a clean working tree, the gate commit
# (HEAD past its CHANGELOG.md/VERSION-only commits) on origin/main, origin/main contained in
# HEAD, and a successful ci.yml run. It sets GATE_OK, GATE_COMMIT, GATE_HEAD and GATE_FAILURES
# (one failure per line).
check_gate() {
  local out
  GATE_OK=false GATE_COMMIT="" GATE_HEAD="" GATE_FAILURES=""

  if ! out="$(fetch_main 2>&1)"; then
    gate_fail "could not fetch $REMOTE: $(one_line "$out")"
  fi
  if ! out="$(git status --porcelain 2>&1)"; then
    gate_fail "could not read the working tree's status: $(one_line "$out")"
  elif [ -n "$out" ]; then
    gate_fail "the working tree is not clean"
  fi

  if ! GATE_HEAD="$(git rev-parse --verify --quiet 'HEAD^{commit}')"; then
    GATE_HEAD=""
    gate_fail "could not resolve HEAD"
    finish_gate
    return 0
  fi
  if ! peel_release_commits "$GATE_HEAD"; then
    gate_fail "could not find the gate commit: $PEEL_ERROR"
    finish_gate
    return 0
  fi
  GATE_COMMIT="$PEEL_GATE"

  case "$(ancestor_state "$GATE_COMMIT" "$REMOTE_MAIN")" in
    yes) ;;
    no) gate_fail "gate commit $(short_sha "$GATE_COMMIT") is not on $REMOTE_MAIN: push it first" ;;
    *) gate_fail "could not check whether $(short_sha "$GATE_COMMIT") is on $REMOTE_MAIN" ;;
  esac
  case "$(ancestor_state "$REMOTE_MAIN" "$GATE_HEAD")" in
    yes) ;;
    no) gate_fail "$REMOTE_MAIN has commits HEAD does not: pull first" ;;
    *) gate_fail "could not check whether HEAD contains $REMOTE_MAIN" ;;
  esac
  if ! check_green_run "$GATE_COMMIT" "$PEELED"; then
    gate_fail "$GREEN_ERROR"
  fi
  finish_gate
}

# check_tag_ci checks only CI for an existing tag $1: ci.yml has a successful run for the tag's
# gate commit. It sets the same GATE_* variables as check_gate.
check_tag_ci() {
  local out tagged
  GATE_OK=false GATE_COMMIT="" GATE_HEAD="" GATE_FAILURES=""
  if ! out="$(fetch_main 2>&1)"; then
    gate_fail "could not fetch $REMOTE: $(one_line "$out")"
  fi
  if ! tagged="$(git rev-parse --verify --quiet "$1^{commit}")"; then
    gate_fail "could not resolve tag $1"
    finish_gate
    return 0
  fi
  if ! peel_release_commits "$tagged"; then
    gate_fail "could not find the gate commit: $PEEL_ERROR"
    finish_gate
    return 0
  fi
  GATE_COMMIT="$PEEL_GATE"
  if ! check_green_run "$GATE_COMMIT" "$PEELED"; then
    gate_fail "$GREEN_ERROR"
  fi
  finish_gate
}

# gate_row prints the one-line gate summary of the last check_gate or check_tag_ci.
gate_row() {
  local row=cleared
  [ "$GATE_OK" = true ] || row=BLOCKED
  if [ -n "$GATE_COMMIT" ]; then row="$row at $(short_sha "$GATE_COMMIT")"; fi
  printf '%s\n' "$row"
}

# read_baseline finds the latest published GitHub release and counts the commits since. It sets
# BASELINE_TAG, BASELINE_PUBLISHED, BASELINE_RANGE and BASELINE_COMMITS; with no release
# published yet the tag and date are empty and the range is HEAD, the whole history. It fails
# with BASELINE_ERROR set.
read_baseline() {
  local out
  BASELINE_TAG="" BASELINE_PUBLISHED="" BASELINE_RANGE="" BASELINE_COMMITS=0 BASELINE_ERROR=""
  if out="$(gh api "repos/$PROJECT_REPO/releases/latest" \
    --jq '.tag_name + " " + .published_at' 2>&1)"; then
    read -r BASELINE_TAG BASELINE_PUBLISHED <<< "$out"
    BASELINE_RANGE="$BASELINE_TAG..HEAD"
  elif is_not_found "$out"; then
    BASELINE_RANGE="HEAD"
  else
    BASELINE_ERROR="find the latest published release: $(one_line "$out")"
    return 1
  fi
  if ! out="$(git rev-list --count "$BASELINE_RANGE" 2>&1)"; then
    BASELINE_ERROR="count the commits in $BASELINE_RANGE: $(one_line "$out")"
    return 1
  fi
  BASELINE_COMMITS="$out"
}

# ---------------------------------------------------------------------------------------------
# CHANGELOG rollup
# ---------------------------------------------------------------------------------------------

# rollup_changelog prints CHANGELOG.md ($1) with every entry under ## [Unreleased] moved under
# a new "## [X.Y.Z] - DATE" heading ($2 the bare version, $3 the date), leaving
# ## [Unreleased] empty above it. It fails, printing the reason to stderr, when the file has no
# ## [Unreleased] heading, no bullet under it, or already a heading for the version.
rollup_changelog() {
  awk -v file="$CHANGELOG_FILE" -v unreleased="$UNRELEASED_HEADING" -v bare="$2" -v date="$3" '
    { line[NR] = $0 }
    END {
      heading = "## [" bare "]"
      at = 0
      for (i = 1; i <= NR; i++) {
        if (index(line[i], heading) == 1) {
          printf "%s:%d: already has a %s heading\n", file, i, heading > "/dev/stderr"
          exit 2
        }
        if (at == 0 && line[i] == unreleased) at = i
      }
      if (at == 0) {
        printf "%s has no %s heading\n", file, unreleased > "/dev/stderr"
        exit 2
      }
      body = at + 1
      while (body <= NR && line[body] ~ /^[[:space:]]*$/) body++
      bullet = 0
      for (i = body; i <= NR; i++) {
        if (index(line[i], "## [") == 1) break
        if (line[i] ~ /^[-*] /) { bullet = 1; break }
      }
      if (!bullet) {
        printf "%s:%d: no bullet under %s to release\n", file, at, unreleased > "/dev/stderr"
        exit 2
      }
      for (i = 1; i < at; i++) print line[i]
      print unreleased
      print ""
      print heading " - " date
      print ""
      for (i = body; i <= NR; i++) print line[i]
    }
  ' "$1"
}

# ---------------------------------------------------------------------------------------------
# Homebrew formula
# ---------------------------------------------------------------------------------------------

# tarball_url prints the GitHub source tarball URL for tag $1: what the formula builds from.
tarball_url() {
  printf 'https://github.com/%s/archive/refs/tags/%s.tar.gz\n' "$PROJECT_REPO" "$1"
}

# formula_pinned_version prints the bare version the formula text $1 builds, read from its
# tarball url, or nothing when its url is not one of this project's tag tarballs.
formula_pinned_version() {
  printf '%s\n' "$1" |
    sed -n "s#^  url \"https://github.com/$PROJECT_REPO/archive/refs/tags/v\([0-9][0-9.]*\)\.tar\.gz\".*#\1#p" |
    head -n 1
}

# formula_sha256 prints the sha256 the formula text $1 pins.
formula_sha256() {
  printf '%s\n' "$1" | sed -n 's#^  sha256 "\([0-9a-f]*\)".*#\1#p' | head -n 1
}

# update_formula prints the formula file $1 with its top-level url set to $2 and its sha256
# to $3. Everything else — the install, post_install, service and caveats blocks — stays as
# it is. It fails when the formula has no top-level url or sha256 line.
update_formula() {
  awk -v url="$2" -v sha="$3" '
    !u && /^  url "/    { print "  url \"" url "\""; u = 1; next }
    !s && /^  sha256 "/ { print "  sha256 \"" sha "\""; s = 1; next }
    { print }
    END { if (!u || !s) exit 3 }
  ' "$1"
}

# read_tap_formula prints the formula from the tap's default branch. It fails, printing gh's
# message, when gh cannot read it.
read_tap_formula() {
  gh api -H "Accept: application/vnd.github.raw" "repos/$TAP_REPO/contents/$FORMULA_PATH" 2>&1
}

# download_tarball downloads the source tarball for tag $1 into directory $2 and prints its
# sha256.
download_tarball() {
  local file="$2/$BINARY_NAME-$1.tar.gz"
  curl -fsSL --retry 3 -o "$file" "$(tarball_url "$1")" || return 1
  shasum -a 256 "$file" | awk '{ print $1 }'
}

# ---------------------------------------------------------------------------------------------
# Publish steps: probe (where a step stands), describe (what publish would do), converge (do it)
# ---------------------------------------------------------------------------------------------

# set_step records step $1's state $2 (done, pending, setup-pending or unknown) and detail $3.
set_step() {
  printf -v "STATE_$1" '%s' "$2"
  printf -v "DETAIL_$1" '%s' "$3"
}

# step_state prints the recorded state of step $1.
step_state() {
  local name="STATE_$1"
  printf '%s\n' "${!name:-}"
}

# step_detail prints the recorded detail of step $1.
step_detail() {
  local name="DETAIL_$1"
  printf '%s\n' "${!name:-}"
}

# probe_tag reports whether origin holds the annotated release tag $1.
probe_tag() {
  local out
  if ! out="$(git ls-remote --tags "$REMOTE" "refs/tags/$1" "refs/tags/$1^{}" 2>&1)"; then
    set_step tag unknown "could not list $REMOTE's tags: $(one_line "$out")"
  elif [ -z "$out" ]; then
    set_step tag pending "$REMOTE has no tag $1"
  elif printf '%s\n' "$out" | grep -qF "refs/tags/$1^{}"; then
    set_step tag "done" "annotated tag $1 on $REMOTE"
  else
    set_step tag unknown "$1 on $REMOTE is a lightweight tag; a release tag must be annotated"
  fi
}

# probe_release reports whether GitHub release $1 exists and is published (not a draft).
probe_release() {
  local out
  if ! out="$(gh release view "$1" --repo "$PROJECT_REPO" --json isDraft --jq .isDraft 2>&1)"; then
    if is_not_found "$out"; then
      set_step release pending "no GitHub release $1"
    else
      set_step release unknown "could not read GitHub release $1: $(one_line "$out")"
    fi
  elif [ "$out" = true ]; then
    set_step release pending "release $1 is a draft"
  else
    set_step release "done" "release $1"
  fi
}

# probe_homebrew reports which version the tap's formula builds.
probe_homebrew() {
  local out formula pinned
  if ! out="$(gh api "repos/$TAP_REPO" --jq .full_name 2>&1)"; then
    if is_not_found "$out"; then
      set_step homebrew setup-pending "no $TAP_REPO repository yet"
    else
      set_step homebrew unknown "could not read the $TAP_REPO repository: $(one_line "$out")"
    fi
    return 0
  fi
  if ! formula="$(read_tap_formula)"; then
    if is_not_found "$formula"; then
      set_step homebrew setup-pending "$TAP_REPO has no $FORMULA_PATH; publish only moves its url and sha256, so add the formula first"
    else
      set_step homebrew unknown "could not read $FORMULA_PATH from $TAP_REPO: $(one_line "$formula")"
    fi
    return 0
  fi
  pinned="$(formula_pinned_version "$formula")"
  if [ -z "$pinned" ]; then
    set_step homebrew unknown "$FORMULA_PATH has no url to a $PROJECT_REPO tag tarball"
  elif [ "$pinned" = "${1#v}" ]; then
    set_step homebrew "done" "formula pins $pinned"
  elif [ "$(version_compare "$pinned" "$1")" = 1 ]; then
    set_step homebrew "done" "formula pins newer $pinned"
  else
    set_step homebrew pending "formula pins $pinned, not ${1#v}"
  fi
}

# probe_smoke reports the smoke test pending always: it is an action publish takes last, not a
# state any remote holds.
probe_smoke() {
  set_step smoke pending "an action, not a remote state: publish runs it last"
}

# probe_all probes every publish step for version $1.
probe_all() {
  local step
  for step in $PUBLISH_STEPS; do
    "probe_$step" "$1"
  done
}

# describe_step prints what converging step $1 for version $2 would do.
describe_step() {
  case "$1" in
    tag) printf 'push HEAD to %s when it is behind, then wait up to %ss for the CI-made annotated tag %s at the %s bump\n' \
      "$REMOTE_MAIN" "$TAG_TIMEOUT" "$2" "$VERSION_FILE" ;;
    release) printf 'create GitHub release %s from the notes file, or publish it if it is a draft\n' "$2" ;;
    homebrew) printf 'download the %s source tarball, point %s in %s at it with its sha256, and push "Update %s to %s"\n' \
      "$2" "$FORMULA_PATH" "$TAP_REPO" "$BINARY_NAME" "${2#v}" ;;
    smoke) printf 'smoke-test %s as published: the release, the formula against the tarball, and brew upgrade when %s is installed through Homebrew here\n' \
      "$2" "$BINARY_NAME" ;;
  esac
}

# converge_tag pushes the gate-checked HEAD to main when origin lacks it, waits for the CI-made
# tag $1 and checks it is annotated and sits on the VERSION bump.
converge_tag() {
  local current out
  if ! current="$(git rev-parse HEAD 2>&1)"; then
    err "resolve HEAD: $(one_line "$current")"
    return 1
  fi
  if [ "$current" != "$GATE_HEAD" ]; then
    err "HEAD moved from $(short_sha "$GATE_HEAD") to $(short_sha "$current") after the gate cleared it: run publish again"
    return 1
  fi
  case "$(ancestor_state "$GATE_HEAD" "$REMOTE_MAIN")" in
    yes) ;;
    no)
      if ! out="$(git push --quiet "$REMOTE" "$GATE_HEAD:refs/heads/$MAIN_BRANCH" 2>&1)"; then
        err "push $(short_sha "$GATE_HEAD") to $REMOTE_MAIN: $(one_line "$out")"
        return 1
      fi
      ;;
    *)
      err "could not check whether $REMOTE_MAIN holds $(short_sha "$GATE_HEAD")"
      return 1
      ;;
  esac
  wait_for_tag "$1" || return 1
  verify_tag "$1"
}

# wait_for_tag polls origin for tag $1 until it appears or TAG_TIMEOUT seconds have passed.
wait_for_tag() {
  local waited=0 failures=0 out
  while :; do
    if out="$(git ls-remote --tags "$REMOTE" "refs/tags/$1" 2>&1)"; then
      [ -z "$out" ] || return 0
      failures=0
    else
      failures=$((failures + 1))
      if [ "$failures" -ge "$MAX_TAG_PROBE_FAILURES" ]; then
        err "list $REMOTE's tags: $(one_line "$out")"
        return 1
      fi
    fi
    if [ "$waited" -ge "$TAG_TIMEOUT" ]; then
      err "$REMOTE had no tag $1 after ${TAG_TIMEOUT}s: check the tag-on-version-bump workflow's run for the push, then run publish again"
      return 1
    fi
    sleep "$TAG_POLL_INTERVAL"
    waited=$((waited + TAG_POLL_INTERVAL))
  done
}

# verify_tag fetches tag $1 and checks it is annotated and on the last commit that changed
# VERSION.
verify_tag() {
  local out tagged bump
  if ! out="$(git fetch --quiet "$REMOTE" "refs/tags/$1:refs/tags/$1" 2>&1)"; then
    err "fetch tag $1: $(one_line "$out")"
    return 1
  fi
  if [ "$(git cat-file -t "$1" 2>/dev/null || true)" != tag ]; then
    err "$1 on $REMOTE is a lightweight tag; a release tag must be annotated"
    return 1
  fi
  tagged="$(git rev-parse "$1^{commit}")" || return 1
  bump="$(git log -1 --format=%H "$GATE_HEAD" -- "$VERSION_FILE")" || return 1
  if [ "$tagged" != "$bump" ]; then
    err "tag $1 is on $(short_sha "$tagged"), not on the $VERSION_FILE bump $(short_sha "$bump")"
    return 1
  fi
}

# converge_release creates GitHub release $1 from the notes file, or publishes the draft an
# interrupted run left.
converge_release() {
  local out
  if ! out="$(gh release view "$1" --repo "$PROJECT_REPO" --json isDraft --jq .isDraft 2>&1)"; then
    if ! is_not_found "$out"; then
      err "read GitHub release $1: $(one_line "$out")"
      return 1
    fi
    if ! out="$(gh release create "$1" --repo "$PROJECT_REPO" --verify-tag --title "$1" \
      --notes-file "$NOTES_PATH" --latest 2>&1)"; then
      err "create GitHub release $1: $(one_line "$out")"
      return 1
    fi
    printf '  %s\n' "$out"
    return 0
  fi
  if [ "$out" = true ]; then
    if ! out="$(gh release edit "$1" --repo "$PROJECT_REPO" --draft=false --latest 2>&1)"; then
      err "publish draft GitHub release $1: $(one_line "$out")"
      return 1
    fi
  fi
}

# converge_homebrew points the tap's formula at tag $1's source tarball and pushes the change.
converge_homebrew() {
  local work="$WORK_ROOT/homebrew" url sha out
  url="$(tarball_url "$1")"
  mkdir -p "$work"
  if ! sha="$(download_tarball "$1" "$work")" || [ -z "$sha" ]; then
    err "download $url"
    return 1
  fi
  if ! out="$(gh repo clone "$TAP_REPO" "$work/tap" -- --quiet 2>&1)"; then
    err "clone $TAP_REPO: $(one_line "$out")"
    return 1
  fi
  if ! update_formula "$work/tap/$FORMULA_PATH" "$url" "$sha" > "$work/formula.rb"; then
    err "$FORMULA_PATH in $TAP_REPO has no top-level url or sha256 line to update"
    return 1
  fi
  if cmp -s "$work/formula.rb" "$work/tap/$FORMULA_PATH"; then
    printf '  %s already holds this %s: nothing to push\n' "$TAP_REPO" "$FORMULA_PATH"
    return 0
  fi
  mv "$work/formula.rb" "$work/tap/$FORMULA_PATH"
  if ! out="$(git -C "$work/tap" commit --quiet -m "Update $BINARY_NAME to ${1#v}" -- "$FORMULA_PATH" 2>&1)"; then
    err "commit to $TAP_REPO: $(one_line "$out")"
    return 1
  fi
  if ! out="$(git -C "$work/tap" push --quiet origin HEAD 2>&1)"; then
    err "push to $TAP_REPO: $(one_line "$out")"
    return 1
  fi
  printf '  pushed "Update %s to %s" to %s (sha256 %s)\n' "$BINARY_NAME" "${1#v}" "$TAP_REPO" "$sha"
}

# converge_smoke runs the smoke test for $1.
converge_smoke() {
  run_smoke "$1"
}

# ---------------------------------------------------------------------------------------------
# Smoke test
# ---------------------------------------------------------------------------------------------

# smoke_report prints one smoke result line and counts it.
smoke_report() {
  printf '%-4s  %s\n' "$1" "$2"
  case "$1" in
    PASS) SMOKE_PASSED=$((SMOKE_PASSED + 1)) ;;
    FAIL) SMOKE_FAILED=$((SMOKE_FAILED + 1)) ;;
    SKIP) SMOKE_SKIPPED=$((SMOKE_SKIPPED + 1)) ;;
  esac
}

# run_smoke checks release $1 from the outside: the GitHub release, the formula against the
# tarball, and — when screen-transit is installed through Homebrew on this machine — that brew
# upgrade moves it onto the version. A check whose tool or input is missing prints SKIP and
# never counts as a pass. It fails when any check fails.
run_smoke() {
  local version="$1" bare="${1#v}" out latest formula pinned pinned_sha sha prefix work
  SMOKE_PASSED=0 SMOKE_FAILED=0 SMOKE_SKIPPED=0
  work="$WORK_ROOT/smoke"
  mkdir -p "$work"

  if ! out="$(gh release view "$version" --repo "$PROJECT_REPO" --json isDraft --jq .isDraft 2>&1)"; then
    smoke_report FAIL "GitHub release $version is published: $(one_line "$out")"
  elif [ "$out" = true ]; then
    smoke_report FAIL "GitHub release $version is published: it is a draft"
  else
    smoke_report PASS "GitHub release $version is published"
  fi

  latest=""
  if out="$(gh api "repos/$PROJECT_REPO/releases/latest" --jq .tag_name 2>&1)"; then latest="$out"; fi
  if [ "$latest" = "$version" ]; then
    smoke_report PASS "GitHub marks $version as the latest release"
  else
    smoke_report SKIP "GitHub marks ${latest:-no release} as the latest release, not $version"
  fi

  if ! formula="$(read_tap_formula)"; then
    smoke_report FAIL "the formula builds $version: $(one_line "$formula")"
  else
    pinned="$(formula_pinned_version "$formula")"
    pinned_sha="$(formula_sha256 "$formula")"
    if [ "$pinned" != "$bare" ]; then
      smoke_report FAIL "the formula builds $version: it pins ${pinned:-no version}"
    elif ! sha="$(download_tarball "$version" "$work")" || [ -z "$sha" ]; then
      smoke_report FAIL "the formula's sha256 matches the $version tarball: the download failed"
    elif [ "$sha" != "$pinned_sha" ]; then
      smoke_report FAIL "the formula's sha256 matches the $version tarball: it pins $pinned_sha, the tarball is $sha"
    else
      smoke_report PASS "the formula builds $version and its sha256 matches the tarball"
    fi
  fi

  if ! command -v brew > /dev/null 2>&1; then
    smoke_report SKIP "brew upgrade moves this machine onto $version: Homebrew is not installed here"
  elif ! brew list --formula "$BINARY_NAME" > /dev/null 2>&1; then
    smoke_report SKIP "brew upgrade moves this machine onto $version: $BINARY_NAME is not installed through Homebrew here"
  elif [ "$latest" != "$version" ]; then
    smoke_report SKIP "brew upgrade moves this machine onto $version: it is not the latest release"
  elif ! out="$(brew update --quiet 2>&1 && brew upgrade "$BINARY_NAME" 2>&1)"; then
    smoke_report FAIL "brew upgrade moves this machine onto $version: $(one_line "$out" | tail -c 300)"
  else
    prefix="$(brew --prefix)"
    out="$("$prefix/bin/$BINARY_NAME" --version 2>&1 || true)"
    if [ "$out" = "$BINARY_NAME $bare" ]; then
      smoke_report PASS "brew upgrade moved this machine onto $version (restart the service: brew services restart $BINARY_NAME)"
    else
      smoke_report FAIL "brew upgrade moves this machine onto $version: --version prints '$(one_line "$out")'"
    fi
  fi

  printf 'smoke: %d passed, %d failed, %d skipped\n' "$SMOKE_PASSED" "$SMOKE_FAILED" "$SMOKE_SKIPPED"
  [ "$SMOKE_FAILED" -eq 0 ]
}

# ---------------------------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------------------------

# read_checkout_version prints VERSION as vX.Y.Z, failing when it is missing or malformed.
read_checkout_version() {
  local raw
  raw="$(tr -d ' \t\r\n' 2>/dev/null < "$VERSION_FILE")" || return 1
  normalize_version "$raw"
}

# print_steps prints the step table rows.
print_steps() {
  local step
  for step in $PUBLISH_STEPS; do
    printf '  %-9s %-14s %s\n' "$step" "$(step_state "$step")" "$(step_detail "$step")"
  done
}

# steps_lines prints one "name<TAB>state<TAB>detail" line per probed step.
steps_lines() {
  local step
  for step in $PUBLISH_STEPS; do
    printf '%s\t%s\t%s\n' "$step" "$(step_state "$step")" "$(step_detail "$step")"
  done
}

# cmd_status reports the gate, the baseline, the highest tag and each publish step.
cmd_status() {
  local version="" is_json=false is_from_checkout=false problems="" is_probed=false
  local arg steps="" highest
  for arg in "$@"; do
    case "$arg" in
      --json) is_json=true ;;
      -*) err "status: unknown flag $arg" && return 2 ;;
      *)
        [ -z "$version" ] || { err "status takes at most one version"; return 2; }
        version="$(normalize_version "$arg")" || { err "status: $arg is not a vX.Y.Z version"; return 2; }
        ;;
    esac
  done
  if [ -z "$version" ]; then
    is_from_checkout=true
    version="$(read_checkout_version)" || {
      version=""
      problems="$(append_line "$problems" "read $VERSION_FILE: it does not hold a bare X.Y.Z")"
    }
  fi

  check_gate
  highest="$(git tag -l 'v*' | highest_release_tag)"
  if ! read_baseline; then
    problems="$(append_line "$problems" "$BASELINE_ERROR")"
  fi

  # A version given on the command line is always probed. VERSION's own is probed only when it
  # is above the baseline, or when no release is published yet.
  if [ -z "$version" ]; then
    is_probed=false
  elif [ "$is_from_checkout" = false ]; then
    is_probed=true
  elif [ -z "$BASELINE_RANGE" ]; then
    is_probed=false
  elif [ -z "$BASELINE_TAG" ]; then
    is_probed=true
  elif [ -n "$(normalize_version "$BASELINE_TAG" || true)" ] &&
    [ "$(version_compare "$version" "$BASELINE_TAG")" = 1 ]; then
    is_probed=true
  fi
  if [ "$is_probed" = true ]; then
    probe_all "$version"
    steps="$(steps_lines)"
    for arg in $PUBLISH_STEPS; do
      if [ "$(step_state "$arg")" = unknown ]; then
        problems="$(append_line "$problems" "could not probe the $arg step: $(step_detail "$arg")")"
      fi
    done
  fi

  if [ "$is_json" = true ]; then
    jq -n \
      --arg version "$version" --arg highest "$highest" \
      --argjson ok "$GATE_OK" --arg commit "$GATE_COMMIT" --arg failures "$GATE_FAILURES" \
      --arg tag "$BASELINE_TAG" --arg published "$BASELINE_PUBLISHED" \
      --arg range "$BASELINE_RANGE" --argjson commits "${BASELINE_COMMITS:-0}" \
      --arg steps "$steps" \
      '{
        version: $version,
        highestTag: $highest,
        gate: {ok: $ok, commit: $commit, failures: ($failures | split("\n") | map(select(length > 0)))},
        baseline: {tag: $tag, published: $published, range: $range, commits: $commits},
        steps: ($steps | split("\n") | map(select(length > 0) | split("\t")
          | {name: .[0], state: .[1], detail: .[2]}))
      }'
  else
    printf 'version      %s\n' "${version:-unknown}"
    printf 'highest tag  %s\n' "${highest:-none}"
    if [ -n "$BASELINE_TAG" ]; then
      printf 'baseline     %s (published %s), %s: %s commits\n' \
        "$BASELINE_TAG" "$BASELINE_PUBLISHED" "$BASELINE_RANGE" "$BASELINE_COMMITS"
    elif [ -n "$BASELINE_RANGE" ]; then
      printf 'baseline     no published release, %s: %s commits\n' "$BASELINE_RANGE" "$BASELINE_COMMITS"
    else
      printf 'baseline     unknown\n'
    fi
    printf 'gate         %s\n' "$(gate_row)"
    if [ -n "$GATE_FAILURES" ]; then
      printf '%s\n' "$GATE_FAILURES" | sed 's/^/             - /'
    fi
    if [ "$is_probed" = true ]; then
      printf 'steps\n'
      print_steps
    elif [ -n "$version" ] && [ -n "$BASELINE_TAG" ]; then
      printf 'steps        not probed: %s is not above the baseline %s\n' "$version" "$BASELINE_TAG"
    else
      printf 'steps        not probed\n'
    fi
  fi

  if [ -n "$problems" ]; then
    printf '%s\n' "$problems" | sed 's/^/release.sh: /' >&2
    return 1
  fi
  if [ "$GATE_OK" != true ]; then
    err "the release gate is blocked"
    return 1
  fi
}

# cmd_prepare makes the two local release commits for a version: the CHANGELOG rollup, then the
# VERSION bump. It pushes nothing and, on any refusal, writes nothing.
cmd_prepare() {
  local version bare refusals="" out highest current rollup today
  [ $# -eq 1 ] || { err "usage: release.sh prepare vX.Y.Z"; return 2; }
  version="$(normalize_version "$1")" || { err "prepare: $1 is not a vX.Y.Z version"; return 2; }
  bare="${version#v}"
  today="$(date +%F)"

  if ! out="$(fetch_main 2>&1)"; then
    refusals="$(append_line "$refusals" "fetch $REMOTE's $MAIN_BRANCH and its tags: $(one_line "$out")")"
  fi
  if ! out="$(git status --porcelain 2>&1)"; then
    refusals="$(append_line "$refusals" "read the working tree's status: $(one_line "$out")")"
  elif [ -n "$out" ]; then
    refusals="$(append_line "$refusals" "the working tree is not clean")"
  fi

  highest="$(git tag -l 'v*' | highest_release_tag)"
  if [ -n "$highest" ] && [ "$(version_compare "$version" "$highest")" != 1 ]; then
    refusals="$(append_line "$refusals" "$version is not above the highest release tag $highest")"
  fi

  if current="$(read_checkout_version)" && [ "$current" = "$version" ]; then
    local major minor patch
    IFS=. read -r major minor patch <<< "$bare"
    refusals="$(append_line "$refusals" "$VERSION_FILE already reads $bare, an unpushed version bump: cut the next patch, v$major.$minor.$((patch + 1)), instead")"
  fi

  if [ ! -f "$CHANGELOG_FILE" ]; then
    refusals="$(append_line "$refusals" "read $CHANGELOG_FILE: no such file")"
  elif ! rollup="$(rollup_changelog "$CHANGELOG_FILE" "$bare" "$today" 2>&1)"; then
    refusals="$(append_line "$refusals" "$rollup")"
  fi

  if [ -n "$refusals" ]; then
    err "refusing to prepare $version, nothing was written:"
    printf '%s\n' "$refusals" | sed 's/^/  /' >&2
    return 1
  fi

  if ! printf '%s\n' "$rollup" > "$CHANGELOG_FILE" ||
    ! git commit --quiet -m "chore(release): cut $version" -- "$CHANGELOG_FILE"; then
    err "could not commit the $CHANGELOG_FILE rollup: restore it with git checkout -- $CHANGELOG_FILE"
    return 1
  fi
  if ! printf '%s\n' "$bare" > "$VERSION_FILE" ||
    ! git commit --quiet -m "chore(version): bump version to $version" -- "$VERSION_FILE"; then
    err "the rollup commit \"chore(release): cut $version\" was made, the version bump was not"
    return 1
  fi
  printf 'committed "chore(release): cut %s"\ncommitted "chore(version): bump version to %s"\nnothing was pushed\n' \
    "$version" "$version"
}

# print_publish prints the publish step table and, on a dry run, the plan.
print_publish() {
  local version="$1" gate="$2" is_dry_run="$3" step
  printf 'version  %s\n' "$version"
  printf 'gate     %s\n' "$gate"
  printf 'steps\n'
  print_steps
  if [ "$is_dry_run" = true ]; then
    printf 'plan (dry run, nothing was changed)\n'
    for step in $PUBLISH_STEPS; do
      if [ "$(step_state "$step")" = pending ]; then
        printf '  %-9s %s\n' "$step" "$(describe_step "$step" "$version")"
      else
        printf '  %-9s skip: %s\n' "$step" "$(step_state "$step")"
      fi
    done
  fi
}

# cmd_publish converges every publish step for a prepared version, skipping each step its probe
# reports done, so a half-finished release is resumed by running it again.
cmd_publish() {
  local version="" notes="" is_dry_run=false refusals="" gate out step head_version
  TAG_TIMEOUT="$DEFAULT_TAG_TIMEOUT"
  while [ $# -gt 0 ]; do
    case "$1" in
      --notes-file) [ $# -ge 2 ] || { err "--notes-file needs a value"; return 2; }; notes="$2"; shift 2 ;;
      --notes-file=*) notes="${1#*=}"; shift ;;
      --dry-run) is_dry_run=true; shift ;;
      --tag-timeout) [ $# -ge 2 ] || { err "--tag-timeout needs a value"; return 2; }; TAG_TIMEOUT="$2"; shift 2 ;;
      --tag-timeout=*) TAG_TIMEOUT="${1#*=}"; shift ;;
      -*) err "publish: unknown flag $1"; return 2 ;;
      *)
        [ -z "$version" ] || { err "publish takes one version"; return 2; }
        version="$(normalize_version "$1")" || { err "publish: $1 is not a vX.Y.Z version"; return 2; }
        shift
        ;;
    esac
  done
  [ -n "$version" ] || { err "usage: release.sh publish vX.Y.Z --notes-file F [--dry-run] [--tag-timeout SECONDS]"; return 2; }
  [[ "$TAG_TIMEOUT" =~ ^[0-9]+$ ]] || { err "--tag-timeout takes whole seconds, got $TAG_TIMEOUT"; return 2; }

  if [ -z "$notes" ]; then
    refusals="$(append_line "$refusals" "--notes-file is required")"
  elif [ ! -s "$notes" ] || [ -z "$(tr -d '[:space:]' < "$notes")" ]; then
    refusals="$(append_line "$refusals" "--notes-file $notes is missing or empty")"
  else
    NOTES_PATH="$(cd "$(dirname "$notes")" && pwd)/$(basename "$notes")"
  fi

  probe_all "$version"
  if [ "$(step_state tag)" != "done" ]; then
    check_gate
    gate="$(gate_row)"
    if [ -n "$GATE_FAILURES" ]; then
      refusals="$(append_line "$refusals" "$(printf '%s\n' "$GATE_FAILURES" | sed 's/^/gate: /')")"
    fi
    if [ -n "$GATE_HEAD" ]; then
      head_version="$(git show "HEAD:$VERSION_FILE" 2>/dev/null | tr -d ' \t\r\n' || true)"
      if [ "$head_version" != "${version#v}" ]; then
        refusals="$(append_line "$refusals" "$VERSION_FILE at HEAD reads \"$head_version\", not ${version#v}: run prepare first")"
      fi
    fi
  elif [ "$(step_state release)" != "done" ]; then
    check_tag_ci "$version"
    gate="CI only, the tag is on $REMOTE: $(gate_row)"
    if [ -n "$GATE_FAILURES" ]; then
      refusals="$(append_line "$refusals" "$(printf '%s\n' "$GATE_FAILURES" | sed 's/^/gate: /')")"
    fi
  else
    gate="not checked: $version is on $REMOTE and released, so the rest converges from remote state"
  fi
  for step in $PUBLISH_STEPS; do
    if [ "$(step_state "$step")" = unknown ]; then
      refusals="$(append_line "$refusals" "could not tell where the $step step stands: $(step_detail "$step")")"
    fi
  done

  if [ "$is_dry_run" = true ]; then
    print_publish "$version" "$gate" true
    if [ -n "$refusals" ]; then
      printf '%s\n' "$refusals" | sed 's/^/release.sh: /' >&2
      return 1
    fi
    return 0
  fi
  if [ -n "$refusals" ]; then
    print_publish "$version" "$gate" false
    err "refusing to publish $version, nothing was changed:"
    printf '%s\n' "$refusals" | sed 's/^/  /' >&2
    return 1
  fi

  for step in $PUBLISH_STEPS; do
    case "$(step_state "$step")" in
      setup-pending)
        printf '%s: skipped, its one-time setup is pending: %s\n' "$step" "$(step_detail "$step")"
        continue
        ;;
      pending) ;;
      *) continue ;;
    esac
    printf '%s: %s\n' "$step" "$(describe_step "$step" "$version")"
    if ! "converge_$step" "$version"; then
      probe_all "$version"
      print_publish "$version" "$gate" false
      err "the $step step failed"
      return 1
    fi
    case "$step" in
      smoke) set_step smoke "done" "passed by this run: no check failed" ;;
      *) set_step "$step" "done" "done by this run" ;;
    esac
  done
  print_publish "$version" "$gate" false
}

# cmd_smoke runs the smoke test on its own.
cmd_smoke() {
  local version
  [ $# -eq 1 ] || { err "usage: release.sh smoke vX.Y.Z"; return 2; }
  version="$(normalize_version "$1")" || { err "smoke: $1 is not a vX.Y.Z version"; return 2; }
  run_smoke "$version"
}

usage() {
  sed -n '2,7p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

main() {
  local command="${1:-help}" rc=0
  [ $# -eq 0 ] || shift
  cd "$(git rev-parse --show-toplevel)"
  WORK_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/screen-transit-release.XXXXXX")"
  trap 'rm -rf "$WORK_ROOT"' EXIT
  case "$command" in
    status) cmd_status "$@" || rc=$? ;;
    prepare) cmd_prepare "$@" || rc=$? ;;
    publish) cmd_publish "$@" || rc=$? ;;
    smoke) cmd_smoke "$@" || rc=$? ;;
    help | -h | --help) usage ;;
    *) err "unknown command $command" && usage >&2 && rc=2 ;;
  esac
  return "$rc"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
