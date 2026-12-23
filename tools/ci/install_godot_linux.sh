#!/usr/bin/env bash
set -euo pipefail

version=4.7.2-stable
release=https://github.com/godotengine/godot-builds/releases/download/$version
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/creature-arena-godot"
template_dir="$HOME/.local/share/godot/export_templates/4.7.2.stable"
mkdir -p "$cache_dir" "$template_dir" "$HOME/.local/bin"

download_checked() {
  local name=$1 expected=$2 destination=$3
  if [[ -f "$destination" ]] && echo "$expected  $destination" | sha256sum -c - >/dev/null; then
    return
  fi
  curl --fail --location --retry 3 --retry-all-errors --output "$destination" "$release/$name"
  echo "$expected  $destination" | sha256sum -c -
}

editor_zip="$cache_dir/Godot_v4.7.2-stable_linux.x86_64.zip"
download_checked Godot_v4.7.2-stable_linux.x86_64.zip \
  cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4 "$editor_zip"
python3 - "$editor_zip" "$HOME/.local/bin/godot" <<'PY'
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as archive:
    with archive.open("Godot_v4.7.2-stable_linux.x86_64") as source:
        with open(sys.argv[2], "wb") as target:
            while block := source.read(1024 * 1024):
                target.write(block)
PY
chmod 755 "$HOME/.local/bin/godot"

# --editor-only: tests need just the headless editor, not about 1 GB of export templates
if [[ "${1:-}" != "--editor-only" && ! -s "$template_dir/web_nothreads_release.zip" ]]; then
  templates="$cache_dir/Godot_v4.7.2-stable_export_templates.tpz"
  download_checked Godot_v4.7.2-stable_export_templates.tpz \
    f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011 "$templates"
  python3 - "$templates" "$template_dir" <<'PY'
import pathlib
import sys
import zipfile

destination = pathlib.Path(sys.argv[2])
with zipfile.ZipFile(sys.argv[1]) as archive:
    names = [name for name in archive.namelist()
             if name == "templates/version.txt" or
             (name.startswith("templates/web_") and name.endswith(".zip"))]
    if "templates/web_nothreads_release.zip" not in names or "templates/version.txt" not in names:
        raise SystemExit("Godot web export templates are missing")
    for name in names:
        (destination / pathlib.Path(name).name).write_bytes(archive.read(name))
PY
  rm -f "$templates"
fi

"$HOME/.local/bin/godot" --headless --version
if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "$HOME/.local/bin" >> "$GITHUB_PATH"
fi
