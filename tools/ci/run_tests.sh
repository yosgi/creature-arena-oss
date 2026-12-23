#!/usr/bin/env bash
# 运行 headless 测试套件（CI 与本地共用）。
#
# 用法：tools/ci/run_tests.sh [all|nonserver|server] [tests/test_x.gd ...]
#   - 不给文件时按分组跑 tests/test_*.gd；server 组 = tests/test_server_*.gd。
#   - 非服务端测试并行（TEST_JOBS，默认 CPU 数）；服务端测试绑定固定端口，严格串行。
#   - 每个测试单独超时（TEST_TIMEOUT 秒，默认 240）：脚本错误可能让 Godot 停在主循环不退出。
#   - 任一测试非零退出、超时，或输出含 "SCRIPT ERROR" / "Parse Error" 即判失败。
# 环境变量：GODOT（默认 godot）、TEST_JOBS、TEST_TIMEOUT、TEST_LOG_DIR（保留每个测试的完整输出）、
#   SKIP_IMPORT=1（已导入过时跳过 --import）、FULL_BALANCE=1（平衡统计跑完整种子数，见 test_args）。
set -uo pipefail

group=${1:-all}
[[ $# -gt 0 ]] && shift
case "$group" in all|nonserver|server) ;; *) echo "unknown group: $group" >&2; exit 2 ;; esac

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$root" || exit 1
export GODOT=${GODOT:-godot}
export TEST_TIMEOUT=${TEST_TIMEOUT:-240}
jobs=${TEST_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}
export TEST_LOG_DIR=${TEST_LOG_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/ca-tests.XXXXXX")}
mkdir -p "$TEST_LOG_DIR"

if [[ $# -gt 0 ]]; then
  nonserver=(); server=()
  for t in "$@"; do
    if [[ ! -f ${t#res://} ]]; then
      echo "test script not found: $t" >&2
      exit 2
    fi
    if [[ $(basename "$t") == test_server_* ]]; then server+=("$t"); else nonserver+=("$t"); fi
  done
else
  nonserver=(); server=()
  for t in tests/test_*.gd; do
    if [[ $(basename "$t") == test_server_* ]]; then server+=("$t"); else nonserver+=("$t"); fi
  done
  [[ $group == server ]] && nonserver=()
  [[ $group == nonserver ]] && server=()
fi

# These suites check real sprites from the optional art package (tools/install_art.py).
# Skip them when it is not installed, so a plain checkout can still be tested.
needs_art=" test_combat_expression test_johto_chikorita test_johto_chinchou test_johto_cleffa test_johto_crobat \
  test_johto_cyndaquil test_johto_hoothoot test_johto_igglybuff test_johto_ledyba test_johto_pichu \
  test_johto_roster_audit test_johto_sentret test_johto_spinarak test_johto_togepi test_johto_totodile \
  test_progress_ui test_roster_100 test_roster_151 test_view_arena "
if [[ ! -f assets/pokemon/pikachu/AnimData.xml && ${#nonserver[@]} -gt 0 ]]; then
  kept=()
  for t in "${nonserver[@]}"; do
    if [[ "$needs_art" == *" $(basename "$t" .gd) "* ]]; then echo "SKIP $t (art package not installed)"; else kept+=("$t"); fi
  done
  nonserver=(${kept[@]+"${kept[@]}"})
fi

if [[ ${SKIP_IMPORT:-0} != 1 ]]; then
  # 全新检出没有 .godot 缓存：先导入一次，否则 class_name / 资源加载会报错
  echo "Importing project..."
  "$GODOT" --headless --path . --import < /dev/null > "$TEST_LOG_DIR/_import.log" 2>&1 || true
fi

# test_pve_balance 是随机 PvE 胜率统计工具（20 个种子约 11 分钟），数值只供人工复核；门禁只需要它的健全性断言
#（数据通过 PveRules.validate、全部对局结束），所以默认 3 个种子、只跑单人逐模板。
# 合作（双线 1v1）由 test_coop_balance 覆盖：按服务端方式随机抽对手，默认 4 个种子 × 3 档。
# FULL_BALANCE=1 跑完整统计（test_pve_balance 20 个种子单人 + 合作逐模板，test_coop_balance 12 个种子）。
test_args() {
  [[ ${FULL_BALANCE:-0} == 1 ]] && return
  case "$(basename "$1" .gd)" in
    test_pve_balance) echo "-- --seeds=3 --mode=solo" ;;
    test_coop_balance) echo "-- --seeds=4" ;;
  esac
}
export -f test_args

# 运行单个测试，结果写一行到 $TEST_LOG_DIR/<name>.result：PASS|FAIL <file> <秒数> <原因>
run_one() {
  local t=$1 name log start pid elapsed=0 rc reason=""
  name=$(basename "$t" .gd)
  log="$TEST_LOG_DIR/$name.log"
  start=$(date +%s)
  # shellcheck disable=SC2046 # test_args 输出的是要拆分的参数
  "$GODOT" --headless --path . -s "$t" $(test_args "$t") < /dev/null > "$log" 2>&1 &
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
  # 已知耗时最长的先启动，缩短并行总时长
  slow_first="test_battle_2v2 test_battle_v3 test_battle_balance test_pve_balance test_progress_interleave test_battle_core test_battle_v5 test_identity_a test_identity_c test_identity_core"
  ordered=()
  for name in $slow_first; do
    for t in "${nonserver[@]}"; do [[ $(basename "$t" .gd) == "$name" ]] && ordered+=("$t"); done
  done
  for t in "${nonserver[@]}"; do
    [[ " $slow_first " == *" $(basename "$t" .gd) "* ]] || ordered+=("$t")
  done
  # shellcheck disable=SC2016 # $1 由 xargs 启动的子 shell 展开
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
    # 失败输出：先列断言失败 / 错误行，再给日志尾部
    grep -nE 'FAIL|SCRIPT ERROR|Parse Error|ERROR' "$TEST_LOG_DIR/$(basename "$t" .gd).log" | head -40
    echo "--- tail ---"
    tail -n 30 "$TEST_LOG_DIR/$(basename "$t" .gd).log"
    echo "::endgroup::"
  fi
done
echo "Summary: $((total - fails))/$total passed, $fails failed (logs: $TEST_LOG_DIR)"
(( fails == 0 ))
