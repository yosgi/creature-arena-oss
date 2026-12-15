#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
stage="$PWD/build/prologue-engine"
out="$PWD/build/prologue-battle"
mkdir -p "$stage/assets/pokemon" "$out"
cp project.godot export_presets.cfg "$stage"
cp -R scenes scripts data "$stage/"
cp -R assets/{fonts,effects,props,ui,terrain,audio,trainers} "$stage/assets/"
forms=$(python3 tools/prologue/roster.py)
for mon in $forms; do
  cp -R "assets/pokemon/$mon" "$stage/assets/pokemon/"
done
cp tools/prologue/battle_client.gd "$stage/scripts/app/battle_client.gd"
sed -i.bak 's|scripts/app/app_main.gd|scripts/app/battle_client.gd|' "$stage/scenes/main.tscn"
godot --headless --log-file "$out/import.log" --editor --quit --path "$stage" >"$out/import.txt" 2>&1
godot --headless --log-file "$out/export.log" --path "$stage" --export-release "Web (Cloudflare Pages)" "$out/index.html" >"$out/export.txt" 2>&1
if grep -q "SCRIPT ERROR:" "$out/export.txt" "$out/import.txt"; then grep "SCRIPT ERROR:" "$out"/*.txt; exit 1; fi
cp tools/prologue/web/battle.html "$out/index.html"
python3 tools/prologue/web_audio.py
gzip -kf "$out/index.wasm" "$out/index.pck" "$out/index.js"
ls -lh "$out"/*.gz
