#!/usr/bin/env bash
# Drains the room server before a deployment (docs/progression_2v2_contract.md, section 4).
#   tools/ci/drain_server.sh          signs a drain request and waits until no match is active;
#                                     after DRAIN_TIMEOUT it undrains and fails, ending no match
#   tools/ci/drain_server.sh undrain  opens the server again after a failed deployment.
# Environment:
#   DRAIN_SSH_KEY         required, private Ed25519 key whose public key is in deploy_signers
#   DRAIN_BASE_URL        default http://localhost:8080
#   DRAIN_TIMEOUT         default 1800 seconds to wait for running matches
#   DRAIN_POLL_INTERVAL   default 15 seconds
#   DRAIN_SEND_ATTEMPTS   default 6 attempts per request on 429, 5xx or network errors
#                         (back-off 5, 10, 20, 30, 30 s)
#   DEPLOY_SIGNERS        default deploy_signers beside this script, used only for the local check
# Signed message, in namespace creature-arena-drain: "creature-arena-drain\n<action>\n<ts>\n<nonce>\n"
# With the defaults it takes at most about 38 minutes, so give the CI step 40.
set -euo pipefail

action=${1:-drain}
if [[ "$action" != drain && "$action" != undrain ]]; then
  echo "Usage: $0 [drain|undrain]" >&2
  exit 2
fi
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
signers=${DEPLOY_SIGNERS:-$here/deploy_signers}
base=${DRAIN_BASE_URL:-http://localhost:8080}
base=${base%/}
timeout=${DRAIN_TIMEOUT:-1800}
interval=${DRAIN_POLL_INTERVAL:-15}
attempts=${DRAIN_SEND_ATTEMPTS:-6}

if [[ ! -s "$signers" ]]; then
  echo "drain: $signers is missing or empty." >&2
  echo "drain: add the CI public key as one line:" >&2
  echo '  creature-arena-ci namespaces="creature-arena-drain" ssh-ed25519 AAAA... creature-arena-ci' >&2
  echo "drain: see docs/server_runbook.md (deploy_signers). Deployment stopped before touching the server." >&2
  exit 1
fi
: "${DRAIN_SSH_KEY:?Set the DRAIN_SSH_KEY}"

scratch=$(mktemp -d)
drained=false
finished=false
cleanup() {
  local code=$?
  # Drained but not finished, for example interrupted: open the server again. If the drain response
  # was lost, the workflow's undrain step and the server's drain_max_seconds take over.
  if [[ "$drained" == true && "$finished" != true ]]; then
    echo "drain: aborted after draining; sending undrain" >&2
    send_retry undrain 3 || true
  fi
  rm -rf "$scratch"
  exit "$code"
}
trap cleanup EXIT

printf '%s\n' "$DRAIN_SSH_KEY" > "$scratch/key"
chmod 600 "$scratch/key"

# The key must be in deploy_signers, or the server would only answer an unexplained 401
pub=$(ssh-keygen -y -f "$scratch/key" | awk '{print $2}')
if ! awk '{for (i = 1; i <= NF; i++) print $i}' "$signers" | grep -qxF "$pub"; then
  echo "drain: the DRAIN_SSH_KEY public key is not listed in $signers" >&2
  exit 1
fi

# Calls /api/admin/drain once. 0 = success (prints the JSON), 1 = retry (429, 5xx, network), 2 = do
# not retry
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

# Bounded back-off, only for 429, 5xx and network errors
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

# Opens the server again; a failure states clearly that production is still draining
undrain_or_warn() {
  if send_retry undrain "$1"; then
    return 0
  fi
  echo "drain: ERROR: PRODUCTION STILL DRAINING (new rooms refused). Run '$0 undrain' manually;" >&2
  echo "drain: the server also lifts the drain by itself after drain_max_seconds (default 45 min)." >&2
  return 1
}

# Prints "<draining> <active_matches>" from /healthz, or "legacy <rooms>" for an old server without
# draining (protocol_version < 3). Any other answer is a failure.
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
  # An old server cannot refuse new rooms, so wait until it has none, or stop this deployment at
  # DRAIN_TIMEOUT.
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
      # The server restarted, or its drain expired or was undone: drain again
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
