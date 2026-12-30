#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$PWD/build/prologue-engine"
out="$PWD/build/prologue-battle"
mkdir -p "$stage/assets/pokemon" "$out"
# The local server compares this with the sources of its day (server/transport/arena_build.py).
sources=$(python3 adventure/server/transport/arena_build.py)
cp project.godot export_presets.cfg "$stage"
cp -R scenes scripts data "$stage/"
# Only the exploration build has a separate inventory of capture balls.
sed -i.bak -e 's/1 个精灵球/1 点能量/g' -e 's/精灵球/能量/g' \
  -e 's/} *球/} 点能量/g' -e 's/球不足/能量不足/g' -e 's/球不够/能量不够/g' \
  -e 's/支援球/支援能量/g' -e 's/1球/1 点能量/g' -e 's/2球/2 点能量/g' \
  -e 's/ot enough \(Poké B\|b\)alls/ot enough energy/g' -e 's/Low balls/Low energy/' \
  -e 's/more Ball(s)/more energy/' -e 's/Poké Ball progress/energy/' \
  -e 's/Poké Balls are available/you have energy/' -e 's/have Poké Balls/have energy/' \
  -e 's/Poké Balls nearly full/Energy nearly full/' -e 's/+1 Poké Ball/+1 energy/' \
  -e 's/% ball"/% energy"/' -e 's/-ball swap/-energy swap/' -e 's/{cost} ball\./{cost} energy./' \
  -e 's/{balls} balls/{balls} energy/' -e 's/"Balls {n}/"Energy {n}/' \
  "$stage/data/i18n/battle.json" "$stage/data/i18n/common.json"
cp -R assets/{fonts,effects,props,ui,terrain,audio} "$stage/assets/"
forms=$(cd adventure/server && python3 -c 'from creatures.roster import ASSETS; from creatures.field_data import FORMS; print(*sorted(set(ASSETS).union(FORMS)))')
for mon in $forms; do
  # The battle draws stand-ins for creatures whose sprites are not installed.
  if [[ -d "assets/pokemon/$mon" ]]; then cp -R "assets/pokemon/$mon" "$stage/assets/pokemon/"; fi
done
cp adventure/battle/battle_client.gd "$stage/scripts/app/battle_client.gd"
sed -i.bak 's|scripts/app/app_main.gd|scripts/app/battle_client.gd|' "$stage/scenes/main.tscn"
godot --headless --log-file "$out/import.log" --editor --quit --path "$stage" >"$out/import.txt" 2>&1
godot --headless --log-file "$out/export.log" --path "$stage" --export-release "Web (Cloudflare Pages)" "$out/index.html" >"$out/export.txt" 2>&1
if grep -q "SCRIPT ERROR:" "$out/export.txt" "$out/import.txt"; then grep "SCRIPT ERROR:" "$out"/*.txt; exit 1; fi
cp adventure/web/battle.html "$out/index.html"
python3 adventure/server/transport/web_audio.py
python3 adventure/server/transport/web_names.py
gzip -kf "$out/index.wasm" "$out/index.pck" "$out/index.js"
echo "$sources" > "$out/sources.txt"
ls -lh "$out"/*.gz
