#!/usr/bin/env bash
# Run the story adventure's Python and browser-module tests.
#
# Usage: tools/ci/test_adventure.sh [test_module ...]
# A page that could not be made or sent is only logged by the server (rooms/room.py: complain), so a module
# with such a line in its log fails as well. A test that wants the error catches it with assertLogs.
# Each module runs in its own process, TEST_JOBS at a time (default: half the CPUs).
# TEST_SHARD_INDEX and TEST_SHARD_COUNT run one part of the modules, as in run_tests.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../adventure" || exit 1

cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
jobs=${TEST_JOBS:-$(( cpus > 1 ? cpus / 2 : 1 ))}
export PYTHONPATH="$PWD/server:$PWD/tests:$PWD/tools${PYTHONPATH:+:$PYTHONPATH}"
logs=$(mktemp -d "${TMPDIR:-/tmp}/adventure-tests.XXXXXX")
export logs

run_module() {
  if python3 -m unittest "$1" > "$logs/$1.log" 2>&1 && ! grep -q "Sending to seat [01] failed" "$logs/$1.log"; then
    echo "PASS $1 ($(sed -n 's/^Ran \([0-9]*\) test.*/\1/p' "$logs/$1.log"))"
  else
    echo "FAIL $1"
    tail -n 40 "$logs/$1.log" >&2
    touch "$logs/failed"
  fi
}
export -f run_module

# Texts without a catalogue entry, unused entries, and placeholders that do not match.
python3 tools/translations.py check > "$logs/translations.log" 2>&1 && echo "PASS translations" || {
  echo "FAIL translations"; tail -n 40 "$logs/translations.log" >&2; touch "$logs/failed"
}

if [[ $# -gt 0 ]]; then
  modules=("$@")
else
  modules=()
  for file in tests/test_*.py; do modules+=("$(basename "$file" .py)"); done
fi
shard_count=${TEST_SHARD_COUNT:-1}
shard_index=${TEST_SHARD_INDEX:-0}
if ! [[ $shard_count =~ ^[1-9][0-9]*$ && $shard_index =~ ^[0-9]+$ ]] || (( shard_index >= shard_count )); then
  echo "Invalid test shard $shard_index/$shard_count" >&2
  exit 2
fi
selected=()
for i in "${!modules[@]}"; do
  (( i % shard_count == shard_index )) && selected+=("${modules[$i]}")
done
# An empty list would still start one run without a name.
if (( ${#selected[@]} == 0 )); then
  echo "No modules in test shard $shard_index/$shard_count" >&2
  exit 2
fi
printf '%s\n' "${selected[@]}" | xargs -P "$jobs" -I{} bash -c 'run_module "$1"' _ {}

node tests/ceremony_test.mjs > "$logs/ceremony.log" 2>&1 && echo "PASS ceremony_test" || {
  echo "FAIL ceremony_test"; tail -n 20 "$logs/ceremony.log" >&2; touch "$logs/failed"
}
echo "Ran $(cat "$logs"/*.log | awk '/^Ran /{n+=$2} END{print n+0}') Python tests. Logs: $logs"
[[ ! -e "$logs/failed" ]]
