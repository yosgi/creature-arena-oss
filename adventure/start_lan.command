#!/bin/bash
# Double-click in Finder. Keep this terminal open for the duration of the game.
set -eu
cd "$(dirname "$0")"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
home=http://127.0.0.1:8870/

adventure_lan_running() {
  curl --noproxy '*' --max-time 1 -fs "${home}info" | grep -q '"lanOrigin"'
}
if adventure_lan_running; then
  open "$home"
  exit 0
fi

if [[ ! -f ../build/prologue-battle/index.pck ]]; then
  bash build_battle.sh
fi
(
  for attempt in {1..30}; do
    sleep 0.2
    if adventure_lan_running; then
      open "$home"
      break
    fi
  done
) &
exec python3 -u server/server.py --lan
