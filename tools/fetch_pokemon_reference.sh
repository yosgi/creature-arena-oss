#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
asset_root="$project_root/assets/pokemon"
revision="d7bec2755646d0ea6ee6027630635b2be62e4788"
base="https://raw.githubusercontent.com/PMDCollab/SpriteCollab/$revision/sprite"

for entry in '0001 bulbasaur' '0004 charmander' '0007 squirtle' '0025 pikachu'; do
  read -r dex name <<< "$entry"
  target="$asset_root/$name"
  mkdir -p "$target"
  for action in Walk Idle Attack Pain HitGround; do
    for kind in Anim Offsets Shadow; do
      file="$action-$kind.png"
      curl --fail --location --silent --show-error "$base/$dex/$file" -o "$target/$file"
    done
  done
  for file in AnimData.xml credits.txt; do
    curl --fail --location --silent --show-error "$base/$dex/$file" -o "$target/$file"
  done
  echo "Downloaded $name reference animations"
done
curl --fail --location --silent --show-error "https://raw.githubusercontent.com/PMDCollab/SpriteCollab/$revision/LICENSE.md" -o "$asset_root/SPRITECOLLAB_LICENSE.md"

# Action sets differ between forms, so fetch only the actions the game's reader uses.
evolution_revision="f31f25893fe2358e73bc9582f2de9a445ddaa9ad"
evolution_base="https://raw.githubusercontent.com/PMDCollab/SpriteCollab/$evolution_revision/sprite"
while read -r dex name actions; do
  target="$asset_root/$name"
  mkdir -p "$target"
  for action in $actions; do
    curl --fail --location --silent --show-error "$evolution_base/$dex/$action-Anim.png" -o "$target/$action-Anim.png"
  done
  for file in AnimData.xml credits.txt; do
    curl --fail --location --silent --show-error "$evolution_base/$dex/$file" -o "$target/$file"
  done
  echo "Downloaded $name evolved reference animations"
done <<'EVOLUTIONS'
0002 ivysaur Idle Walk Attack Hurt Sleep
0003 venusaur Idle Walk Attack Hurt Sleep
0005 charmeleon Idle Walk Attack Pain HitGround
0006 charizard Idle Walk Attack Hurt Faint
0008 wartortle Idle Walk Attack Hurt Sleep
0009 blastoise Idle Walk Attack Hurt Sleep
0026 raichu Idle Walk Attack Pain HitGround
EVOLUTIONS
