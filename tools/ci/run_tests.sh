#!/usr/bin/env bash
# Run the headless Godot test suites, in CI and locally.
#
# Usage: tools/ci/run_tests.sh [all|nonserver|server] [tests/area/test_x.gd ...]
#   - Without files it runs every tests/*/test_*.gd of the group; tests/server is the server group.
#   - Other suites run in parallel. Server suites bind fixed ports, so they run one after another.
#   - A suite fails on a non-zero exit, a timeout, or a script or parse error in its output. The
#     timeout matters because a script error can leave Godot in its main loop.
#   - Every suite gets an empty home folder, so none reads or writes the saves of the person running it.
# Suites describe themselves in comment lines, which tests/run_all.gd reads too:
#   # suite: needs-art          skipped when the art package is not installed
#   # suite: slow               started first, which shortens the parallel run
#   # suite: quick-args <args>  arguments used unless FULL_BALANCE=1
# Environment: GODOT (default godot), TEST_JOBS (default: CPU count), TEST_TIMEOUT (default 480 s),
#   TEST_LOG_DIR (keeps the full output), SKIP_IMPORT=1 (project already imported), FULL_BALANCE=1,
#   TEST_SHARD_INDEX and TEST_SHARD_COUNT (run one part of the non-server suites).
set -uo pipefail

group=${1:-all}
[[ $# -gt 0 ]] && shift
case "$group" in all|nonserver|server) ;; *) echo "unknown group: $group" >&2; exit 2 ;; esac

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$root" || exit 1
export GODOT=${GODOT:-godot}
export TEST_TIMEOUT=${TEST_TIMEOUT:-480}
jobs=${TEST_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}
export TEST_LOG_DIR=${TEST_LOG_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/ca-tests.XXXXXX")}
mkdir -p "$TEST_LOG_DIR"
# Python modules installed for the user stay available in the empty homes.
PYTHONUSERBASE=${PYTHONUSERBASE:-$(python3 -m site --user-base 2>/dev/null)}
export PYTHONUSERBASE
# Godot finds no user:// in a path with "//", and TMPDIR ends with a slash on a Mac.
tmp=${TMPDIR:-/tmp}
TEST_HOMES=$(mktemp -d "${tmp%/}/ca-homes.XXXXXX") || exit 1
export TEST_HOMES
trap 'rm -rf "$TEST_HOMES"' EXIT

# Run Godot with the empty home folder $1. Linux looks at the XDG folders before HOME.
godot_at() {
  local home="$TEST_HOMES/$1"
  shift
  mkdir -p "$home" || return 1
  HOME="$home" XDG_DATA_HOME="$home" XDG_CONFIG_HOME="$home" XDG_CACHE_HOME="$home" exec "$GODOT" "$@"
}
export -f godot_at

if [[ $# -gt 0 ]]; then
  nonserver=(); server=()
  for t in "$@"; do
    if [[ ! -f ${t#res://} ]]; then
      echo "test script not found: $t" >&2
      exit 2
    fi
    if [[ $t == *tests/server/* ]]; then server+=("$t"); else nonserver+=("$t"); fi
  done
else
  nonserver=(); server=()
  for t in tests/*/test_*.gd; do
    if [[ $t == *tests/server/* ]]; then server+=("$t"); else nonserver+=("$t"); fi
  done
  [[ $group == server ]] && nonserver=()
  [[ $group == nonserver ]] && server=()
fi

has_tag() { grep -qxF "# suite: $2" "${1#res://}"; }

if [[ ! -f assets/pokemon/pikachu/AnimData.xml && ${#nonserver[@]} -gt 0 ]]; then
  kept=()
  for t in "${nonserver[@]}"; do
    if has_tag "$t" needs-art; then echo "SKIP $t (art package not installed, see tools/install_art.py)"; else kept+=("$t"); fi
  done
  nonserver=(${kept[@]+"${kept[@]}"})
fi

if [[ ${SKIP_IMPORT:-0} != 1 ]]; then
  # A fresh checkout has no .godot cache, and resources cannot load before an import.
  echo "Importing project..."
  (godot_at _import --headless --path . --import) < /dev/null > "$TEST_LOG_DIR/_import.log" 2>&1 || true
fi

# The balance suites are statistics for people; a few seeds are enough for their sanity checks.
test_args() {
  [[ ${FULL_BALANCE:-0} == 1 ]] && return
  local args
  args=$(sed -n 's/^# suite: quick-args //p' "${1#res://}")
  [[ -n $args ]] && echo "-- $args"
}
export -f test_args

# Run one suite and write "PASS|FAIL <file> <seconds> <reason>" to $TEST_LOG_DIR/<name>.result.
run_one() {
  local t=$1 name log start pid elapsed=0 rc reason=""
  name=$(basename "$t" .gd)
  log="$TEST_LOG_DIR/$name.log"
  start=$(date +%s)
  # shellcheck disable=SC2046 # test_args prints separate words
  godot_at "$name" --headless --path . -s "$t" $(test_args "$t") < /dev/null > "$log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    elapsed=$(( $(date +%s) - start ))
    if (( elapsed >= TEST_TIMEOUT )); then
      kill "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null
      reason="timeout after ${TEST_TIMEOUT}s"
      break
    fi
    sleep 1
  done
  wait "$pid" 2>/dev/null; rc=$?
  elapsed=$(( $(date +%s) - start ))
  if [[ -z $reason && $rc -ne 0 ]]; then reason="exit $rc"; fi
  if [[ -z $reason ]] && grep -qE 'SCRIPT ERROR|Parse Error' "$log"; then reason="script error"; fi
  if [[ -z $reason ]]; then
    echo "PASS $t ${elapsed}s" > "$TEST_LOG_DIR/$name.result"
  else
    echo "FAIL $t ${elapsed}s $reason" > "$TEST_LOG_DIR/$name.result"
  fi
  cat "$TEST_LOG_DIR/$name.result"
}
export -f run_one

if (( ${#nonserver[@]} > 0 )); then
  echo "Preparing ${#nonserver[@]} non-server tests (jobs=$jobs, timeout=${TEST_TIMEOUT}s)..."
  ordered=(); rest=()
  for t in "${nonserver[@]}"; do
    if has_tag "$t" slow; then ordered+=("$t"); else rest+=("$t"); fi
  done
  ordered+=(${rest[@]+"${rest[@]}"})
  shard_count=${TEST_SHARD_COUNT:-1}
  shard_index=${TEST_SHARD_INDEX:-0}
  if ! [[ $shard_count =~ ^[1-9][0-9]*$ && $shard_index =~ ^[0-9]+$ ]] || (( shard_index >= shard_count )); then
    echo "Invalid test shard $shard_index/$shard_count" >&2
    exit 2
  fi
  if (( shard_count > 1 )); then
    selected=()
    for i in "${!ordered[@]}"; do
      (( i % shard_count == shard_index )) && selected+=("${ordered[$i]}")
    done
    ordered=("${selected[@]}")
    nonserver=("${selected[@]}")
    echo "Shard $((shard_index + 1))/$shard_count: ${#ordered[@]} non-server tests"
  fi
  if (( ${#ordered[@]} > 0 )); then
    # shellcheck disable=SC2016 # the shell started by xargs expands $1
    printf '%s\n' "${ordered[@]}" | xargs -P "$jobs" -I{} bash -c 'run_one "$1"' _ {}
  fi
fi
if (( ${#server[@]} > 0 )); then
  echo "Running ${#server[@]} server tests sequentially..."
  for t in "${server[@]}"; do run_one "$t"; done
fi

fails=0; total=0
for t in ${nonserver[@]+"${nonserver[@]}"} ${server[@]+"${server[@]}"}; do
  [[ -z $t ]] && continue
  total=$((total + 1))
  r="$TEST_LOG_DIR/$(basename "$t" .gd).result"
  if [[ ! -f $r ]] || ! grep -q '^PASS' "$r"; then
    fails=$((fails + 1))
    echo "::group::FAILED $t $( [[ -f $r ]] && cut -d' ' -f3- "$r")"
    # List failed checks and errors first, then the end of the log.
    grep -nE 'FAIL|SCRIPT ERROR|Parse Error|ERROR' "$TEST_LOG_DIR/$(basename "$t" .gd).log" | head -40
    echo "--- tail ---"
    tail -n 30 "$TEST_LOG_DIR/$(basename "$t" .gd).log"
    echo "::endgroup::"
  fi
done
echo "Summary: $((total - fails))/$total passed, $fails failed (logs: $TEST_LOG_DIR)"
(( fails == 0 ))
