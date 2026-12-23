#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$PWD/build/prologue-engine"
out="$PWD/build/prologue-battle"
mkdir -p "$stage/assets/pokemon" "$out"
cp project.godot export_presets.cfg "$stage"
cp -R scenes scripts data "$stage/"
# Only the exploration build has a separate inventory of capture balls.
sed -i.bak -e 's/1 个精灵球/1 点能量/g' -e 's/精灵球/能量/g' \
  -e 's/} *球/} 点能量/g' -e 's/球不足/能量不足/g' -e 's/球不够/能量不够/g' \
  -e 's/支援球/支援能量/g' -e 's/1球/1 点能量/g' -e 's/2球/2 点能量/g' \
  "$stage/data/i18n/battle.json" "$stage/data/i18n/common.json"
cp -R assets/{fonts,effects,props,ui,terrain,audio} "$stage/assets/"
forms=$(cd adventure/server && python3 -c 'from creatures.roster import ASSETS; from creatures.field_data import FORMS; print(*sorted(set(ASSETS).union(FORMS)))')
for mon in $forms; do
  cp -R "assets/pokemon/$mon" "$stage/assets/pokemon/"
done
cp adventure/battle/battle_client.gd "$stage/scripts/app/battle_client.gd"
sed -i.bak 's|scripts/app/app_main.gd|scripts/app/battle_client.gd|' "$stage/scenes/main.tscn"
godot --headless --log-file "$out/import.log" --editor --quit --path "$stage" >"$out/import.txt" 2>&1
godot --headless --log-file "$out/export.log" --path "$stage" --export-release "Web (Cloudflare Pages)" "$out/index.html" >"$out/export.txt" 2>&1
if grep -q "SCRIPT ERROR:" "$out/export.txt" "$out/import.txt"; then grep "SCRIPT ERROR:" "$out"/*.txt; exit 1; fi
cp adventure/web/battle.html "$out/index.html"
python3 adventure/server/transport/web_audio.py
gzip -kf "$out/index.wasm" "$out/index.pck" "$out/index.js"
ls -lh "$out"/*.gz
