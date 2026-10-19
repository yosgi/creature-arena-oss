#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
source_ref="${1:-HEAD}"
source_commit="$(git -C "$repo_root" rev-parse "$source_ref")"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/creature-arena-pages.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$work_dir/source" "$work_dir/source/build/web"
# Export only the committed tree. Local official reference sprites and in-progress edits cannot enter the web package.
git -C "$repo_root" archive "$source_commit" | tar -xf - -C "$work_dir/source"
godot --headless --editor --quit --path "$work_dir/source" > "$work_dir/import.log" 2>&1 || {
  cat "$work_dir/import.log" >&2
  exit 1
}
godot --headless --path "$work_dir/source" --export-release "Web (Cloudflare Pages)" "$work_dir/source/build/web/index.html" > "$work_dir/export.log" 2>&1 || {
  cat "$work_dir/export.log" >&2
  exit 1
}
ARENA_SOURCE_COMMIT="$source_commit" python3 "$repo_root/tools/cloudflare/package.py" "$work_dir/source/build/web" "$repo_root/build/cloudflare"
