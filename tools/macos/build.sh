#!/bin/bash
# Build a self-contained universal native client with a bundled WebKit adventure runtime.
set -euo pipefail
cd "$(dirname "$0")/../.."
# The files of the working tree go into the app: with changes that are in no commit, its number would not tell what is inside.
if [[ -n "$(git status --porcelain)" ]]; then
    echo "Commit or remove these changes first:" >&2; git status --short | head -20 >&2; exit 1
fi
out="$PWD/build/macos"
mkdir -p "$out"
stage="$(mktemp -d "$out/work.XXXXXXXX")"
trap 'if [ "$?" -eq 0 ]; then rm -rf "$stage"; else echo "Build diagnostics: $stage" >&2; fi' EXIT
app="$stage/Pokémon Rumblefield.app"
arena="$app/Contents/Helpers/Arena.app"
work="$stage/project"
mkdir -p "$work"
version="$(godot --version | cut -d. -f1-3)"
template="${MACOS_TEMPLATE:-$HOME/Library/Application Support/Godot/export_templates/$version.stable/macos.zip}"
if [[ ! -r "$template" ]]; then echo "Set MACOS_TEMPLATE to the Godot $version macos.zip" >&2; exit 1; fi
source_ref="${SOURCE_REF:-HEAD}"
if ! git diff --quiet "$source_ref" HEAD --; then
    echo "SOURCE_REF must match the base checked out tree" >&2; exit 1
fi
rev="$(git rev-parse --short "$source_ref")"
build="$(date +%y%m%d%H%M)"
app_version="${APP_VERSION:-1.1.39}"
if [[ ! "$app_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "APP_VERSION must have three numeric components" >&2; exit 1; fi
cp -R project.godot scripts scenes data assets "$work/"
# ARM64 export requires mobile texture import in the staging project only.
printf '\n[rendering]\ntextures/vram_compression/import_etc2_astc=true\n' >>"$work/project.godot"
cp tools/macos/medallion.svg "$work/"
python3 - "$work" "$template" "$build" "$app_version" <<'PY'
import sys, pathlib
p=pathlib.Path(sys.argv[1])
s=pathlib.Path('tools/macos/preset.cfg').read_text()
s=s.replace('@MAC_TEMPLATE@',str(pathlib.Path(sys.argv[2]).resolve())).replace('@BUILD@',sys.argv[3]).replace('@APP_VERSION@',sys.argv[4])
s=s.replace('data/i18n/*.json',','.join(str(d)+'/*.json' for d in sorted(pathlib.Path('data').iterdir()) if d.is_dir()))
(p/'export_presets.cfg').write_text(s)
PY
run_engine() {
    local log="$out/$1.log"
    shift
    if ! godot --headless --path "$work" --log-file "$stage/engine.log" "$@" >"$log" 2>&1 || grep -Eq 'SCRIPT ERROR:|^ERROR:|Export failed' "$log"; then
        grep -E 'SCRIPT ERROR:|^ERROR:|Export failed' "$log" | head -25 || true
        tail -12 "$log"; exit 1
    fi
}
run_engine import --editor --quit
run_engine export --export-release macOS "$stage/Arena.app"
# The app the player opens is the WebKit shell with the story. The Godot export goes inside it.
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
mv "$stage/Arena.app" "$arena"
test -d "$arena/Contents/MacOS"
bash adventure/build_battle.sh
python3 tools/macos/offline.py "$app/Contents/Resources/embedded"
python3 tools/macos/notices.py "$app/Contents/Resources/Licences" "$work"
cp tools/macos/controller.js "$app/Contents/Resources/"
cp tools/macos/Adventure.swift "$stage/main.swift"
for arch in arm64 x86_64; do
    xcrun swiftc -O -target "$arch-apple-macos13.0" "$stage/main.swift" tools/macos/Controllers.swift -o "$stage/$arch"
done
lipo -create "$stage/arm64" "$stage/x86_64" -output "$app/Contents/MacOS/Rumblefield"
cp "$arena/Contents/Resources/icon.icns" "$app/Contents/Resources/"
python3 - "$app" "$arena" "$rev" "$app_version" "${ADVENTURE_SITE:-http://127.0.0.1:8080/prologue/}" <<'PY'
from pathlib import Path
import sys,plistlib
app,arena=(Path(p)/'Contents/Info.plist' for p in sys.argv[1:3])
info=plistlib.loads(arena.read_bytes())
# ZIP tools may normalize accented filenames between NFC and NFD. Keep
# signed resource paths ASCII and retain the display name in the plist.
binary=info['CFBundleExecutable']
(arena.parent/'MacOS'/binary).rename(arena.parent/'MacOS'/'Arena')
(arena.parent/'Resources'/(binary+'.pck')).rename(arena.parent/'Resources'/'Arena.pck')
info.pop('LSMinimumSystemVersionByArchitecture',None)
info.update(LSMinimumSystemVersion='13.0',CFBundleExecutable='Arena',CFBundleShortVersionString=sys.argv[4],RumblefieldSource=sys.argv[3])
arena.write_bytes(plistlib.dumps(info))
app.write_bytes(plistlib.dumps(dict(
    # Keep ".adventure": WebKit stores the keys of the players' adventures under this identifier.
    CFBundleExecutable='Rumblefield',CFBundleIdentifier=info['CFBundleIdentifier']+'.adventure',
    CFBundleName='Pokémon Rumblefield',CFBundleDisplayName='Pokémon Rumblefield',
    CFBundlePackageType='APPL',CFBundleIconFile='icon.icns',LSApplicationCategoryType='public.app-category.games',
    CFBundleShortVersionString=info['CFBundleShortVersionString'],CFBundleVersion=info['CFBundleVersion'],
    RumblefieldSource=sys.argv[3],
    LSMinimumSystemVersion='13.0',AdventureSite=sys.argv[5],NSHighResolutionCapable=True)))
PY
codesign --force --sign - --timestamp=none "$arena"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=4 "$app"
dest="$out/$app_version-$rev-$(date +%Y%m%d-%H%M%S)"
mkdir "$dest"
mv "$app" "$dest/"
ditto -c -k --sequesterRsrc --keepParent "$dest/Pokémon Rumblefield.app" "$dest/Rumblefield-macOS-universal.zip"
echo "$dest"
