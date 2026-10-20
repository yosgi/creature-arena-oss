#!/usr/bin/env bash
# 部署前排空房间服务（docs/progression_2v2_contract.md 第 4 节）。
#   tools/ci/drain_server.sh            签名调用 drain，每 DRAIN_POLL_INTERVAL 秒轮询 /healthz，
#                                       active_matches == 0 后返回 0；超过 DRAIN_TIMEOUT 秒则 undrain 并失败退出（不中断比赛）。
#   tools/ci/drain_server.sh undrain    签名调用 undrain（部署失败、旧进程仍在排空时恢复开房）。
# 环境变量：
#   EC2_DEPLOY_SSH_KEY   必填，CI 的 Ed25519 私钥（与 EC2 部署共用同一 Actions secret）
#   DRAIN_BASE_URL       默认 https://arena-api.example.com
#   DRAIN_TIMEOUT        默认 1800（秒）：等待对局结束（或旧版服务端房间清空）的上限
#   DRAIN_POLL_INTERVAL  默认 15（秒）
#   DRAIN_SEND_ATTEMPTS  默认 6：单次 drain / undrain 请求遇 429 / 5xx / 网络错误时的最多尝试次数
#                        （退避 5、10、20、30、30 秒，加上每次最多 20 秒请求超时，最坏约 3.5 分钟）
#   DEPLOY_SIGNERS       默认本目录下 deploy_signers（服务端用同一文件验签；本地只用于预检）
# 签名消息 = "creature-arena-drain\n<action>\n<ts>\n<nonce>\n"，命名空间 creature-arena-drain。
# 最坏耗时（默认值）：预检 / 健康检查约 1 分钟 + drain 请求 3.5 分钟 + 等待 30 分钟 + undrain 3.5 分钟 ≈ 38 分钟，
# 与 deploy.yml 中该步骤的 timeout-minutes（40）一致。
set -euo pipefail

action=${1:-drain}
if [[ "$action" != drain && "$action" != undrain ]]; then
  echo "Usage: $0 [drain|undrain]" >&2
  exit 2
fi
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
signers=${DEPLOY_SIGNERS:-$here/deploy_signers}
base=${DRAIN_BASE_URL:-https://arena-api.example.com}
base=${base%/}
timeout=${DRAIN_TIMEOUT:-1800}
interval=${DRAIN_POLL_INTERVAL:-15}
attempts=${DRAIN_SEND_ATTEMPTS:-6}

if [[ ! -s "$signers" ]]; then
  echo "drain: $signers is missing or empty." >&2
  echo "drain: add the CI public key as one line:" >&2
  echo '  creature-arena-ci namespaces="creature-arena-drain" ssh-ed25519 AAAA... creature-arena-ci' >&2
  echo "drain: see docs/continuous_deployment.md (deploy_signers). Deployment stopped before touching the server." >&2
  exit 1
fi
: "${EC2_DEPLOY_SSH_KEY:?Set the EC2_DEPLOY_SSH_KEY Actions secret}"

scratch=$(mktemp -d)
drained=false
finished=false
cleanup() {
  local code=$?
  # 已排空但没有正常完成（被中断 / 意外错误）：恢复开房，避免服务器一直拒绝新房间。
  # drain 响应丢失（drained 未置位）时由 deploy.yml 的 undrain 步骤与服务端 drain_max_seconds 兜底。
  if [[ "$drained" == true && "$finished" != true ]]; then
    echo "drain: aborted after draining; sending undrain" >&2
    send_retry undrain 3 || true
  fi
  rm -rf "$scratch"
  exit "$code"
}
trap cleanup EXIT

printf '%s\n' "$EC2_DEPLOY_SSH_KEY" > "$scratch/key"
chmod 600 "$scratch/key"

# 预检：私钥对应的公钥必须在 deploy_signers 中（否则服务端只会回 401，原因不透明）
pub=$(ssh-keygen -y -f "$scratch/key" | awk '{print $2}')
if ! awk '{for (i = 1; i <= NF; i++) print $i}' "$signers" | grep -qxF "$pub"; then
  echo "drain: the EC2_DEPLOY_SSH_KEY public key is not listed in $signers" >&2
  exit 1
fi

# 调用一次 /api/admin/drain。返回 0 成功（打印响应 JSON）；2 = 不应重试（400 / 401 等）；1 = 可重试（429 / 5xx / 网络错误）
send_once() {
  local act=$1 ts nonce status
  ts=$(date +%s)
  nonce=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
  printf 'creature-arena-drain\n%s\n%s\n%s\n' "$act" "$ts" "$nonce" > "$scratch/msg"
  ssh-keygen -q -Y sign -n creature-arena-drain -f "$scratch/key" < "$scratch/msg" > "$scratch/sig"
  python3 - "$act" "$ts" "$nonce" "$scratch/sig" > "$scratch/body" <<'PY'
import json, sys
act, ts, nonce, sig_path = sys.argv[1:]
with open(sig_path) as f:
    sig = f.read()
print(json.dumps({"action": act, "ts": int(ts), "nonce": nonce, "signature": sig}))
PY
  status=$(curl --silent --max-time 20 -o "$scratch/resp" -w '%{http_code}' \
    -H 'Content-Type: application/json' --data-binary "@$scratch/body" "$base/api/admin/drain") || status=000
  case "$status" in
    200)
      cat "$scratch/resp"
      echo
      return 0 ;;
    401)
      echo "drain: $act rejected with HTTP 401 (signature not accepted)." >&2
      echo "drain: check that the RUNNING server's tools/ci/deploy_signers lists this CI key and that the runner clock is correct (±300 s)." >&2
      return 2 ;;
    400|404|405)
      echo "drain: $act rejected with HTTP $status: $(head -c 300 "$scratch/resp" 2>/dev/null)" >&2
      return 2 ;;
    *)
      echo "drain: $act got HTTP $status (rate limited / server or network error); will retry" >&2
      return 1 ;;
  esac
}

# 有上限的退避重试：只重试 429 / 5xx / 网络错误
send_retry() {
  local act=$1 max=$2 i delay=5 rc
  for ((i = 1; i <= max; i++)); do
    rc=0
    send_once "$act" || rc=$?
    if (( rc == 0 )); then
      return 0
    fi
    if (( rc == 2 )); then
      return 2
    fi
    if (( i < max )); then
      sleep "$delay"
      delay=$(( delay * 2 > 30 ? 30 : delay * 2 ))
    fi
  done
  echo "drain: $act failed after $max attempts" >&2
  return 1
}

# 恢复开房；失败时明确报告生产仍在排空
undrain_or_warn() {
  if send_retry undrain "$1"; then
    return 0
  fi
  echo "drain: ERROR: PRODUCTION STILL DRAINING (new rooms refused). Run '$0 undrain' manually;" >&2
  echo "drain: the server also lifts the drain by itself after drain_max_seconds (default 45 min)." >&2
  return 1
}

# 读取 /healthz：输出 "<draining> <active_matches>"；
# 不支持排空的旧版本（无 draining 字段且 protocol_version < 3）输出 "legacy <rooms>"；其他不合规的响应视为失败
health() {
  curl --fail --silent --show-error --max-time 10 "$base/healthz" | python3 -c '
import json, sys
d = json.load(sys.stdin)
dr, am, pv, rooms = d.get("draining"), d.get("active_matches"), d.get("protocol_version"), d.get("rooms")
num = lambda v: isinstance(v, (int, float)) and not isinstance(v, bool) and v >= 0
if dr is None and am is None and num(pv) and pv < 3 and num(rooms):
    print("legacy %d" % int(rooms))
elif isinstance(dr, bool) and num(am):
    print("%s %d" % ("true" if dr else "false", int(am)))
else:
    sys.exit("unexpected /healthz response")
'
}

if [[ "$action" == undrain ]]; then
  finished=true
  undrain_or_warn "$attempts"
  echo "drain: server undrained"
  exit 0
fi

start=$(date +%s)
first=""
for ((i = 1; i <= 6; i++)); do
  if first=$(health); then
    break
  fi
  first=""
  echo "drain: /healthz check failed; retrying" >&2
  sleep 10
done
if [[ -z "$first" ]]; then
  echo "drain: $base/healthz is unreachable or malformed; deployment stopped" >&2
  exit 1
fi

if [[ "$first" == legacy* ]]; then
  # 首次升级：线上仍是不支持排空的旧版本（protocol_version < 3、无 draining 字段），无法拒绝新房间；
  # 只能等它没有任何未关闭房间时再部署（DRAIN_TIMEOUT 内等不到则停止本次部署）。
  echo "drain: server predates drain support; waiting until it has no open rooms (one-time upgrade path)" >&2
  while true; do
    now=$(date +%s)
    if state=$(health) && [[ "$state" =~ ^legacy\ ([0-9]+)$ ]]; then
      rooms=${BASH_REMATCH[1]}
      echo "drain: legacy server rooms=$rooms elapsed=$((now - start))s"
      if (( rooms == 0 )); then
        echo "drain: legacy server is idle; safe to deploy"
        finished=true
        exit 0
      fi
    else
      echo "drain: /healthz check failed or changed shape; retrying" >&2
    fi
    if (( now - start >= timeout )); then
      echo "drain: legacy server still had open rooms after ${timeout}s; deployment stopped (rerun later)" >&2
      finished=true
      exit 1
    fi
    sleep "$interval"
  done
fi

if ! send_retry drain "$attempts"; then
  echo "drain: could not drain the server; deployment stopped" >&2
  exit 1
fi
drained=true
while true; do
  now=$(date +%s)
  if state=$(health) && [[ "$state" =~ ^(true|false)\ [0-9]+$ ]]; then
    read -r draining active <<< "$state"
    echo "drain: draining=$draining active_matches=$active elapsed=$((now - start))s"
    if [[ "$draining" == false ]]; then
      # 服务端重启、自动失效或被手动 undrain：重新排空
      echo "drain: server is not draining (restarted / expired?); draining again"
      send_retry drain "$attempts" || echo "drain: re-drain failed; will retry on next poll" >&2
    elif (( active == 0 )); then
      echo "drain: no active matches; safe to deploy"
      finished=true
      exit 0
    fi
  else
    echo "drain: /healthz check failed; retrying" >&2
  fi
  if (( now - start >= timeout )); then
    echo "drain: active matches did not finish within ${timeout}s; undraining and stopping the deployment" >&2
    finished=true
    undrain_or_warn "$attempts" || true
    exit 1
  fi
  sleep "$interval"
done
