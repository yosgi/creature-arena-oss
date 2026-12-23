#!/bin/bash
# Build a self-contained universal native client with a bundled WebKit adventure runtime.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/build/macos"
mkdir -p "$out"
stage="$(mktemp -d "$out/work.XXXXXXXX")"
trap 'if [ "$?" -eq 0 ]; then rm -rf "$stage"; else echo "Build diagnostics: $stage" >&2; fi' EXIT
app="$stage/Pokémon Rumblefield.app"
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
app_version="${APP_VERSION:-1.1.33}"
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
run_engine export --export-release macOS "$app"
test -d "$app/Contents/MacOS"
helper="$app/Contents/Helpers/Adventure.app"
mkdir -p "$helper/Contents/MacOS" "$helper/Contents/Resources"
bash tools/prologue/build_battle.sh
python3 tools/macos/offline.py "$helper/Contents/Resources/embedded"
cp tools/macos/controller.js "$helper/Contents/Resources/"
cp tools/macos/Adventure.swift "$stage/main.swift"
for arch in arm64 x86_64; do
    xcrun swiftc -O -target "$arch-apple-macos12.0" "$stage/main.swift" tools/macos/Controllers.swift -o "$stage/$arch"
done
lipo -create "$stage/arm64" "$stage/x86_64" -output "$helper/Contents/MacOS/Adventure"
cp "$app/Contents/Resources/icon.icns" "$helper/Contents/Resources/"
python3 - "$app" "$helper" "$rev" "$app_version" "${ADVENTURE_SITE:-http://127.0.0.1:8080/prologue/}" <<'PY'
from pathlib import Path
import sys,plistlib
app,helper=(Path(p)/'Contents/Info.plist' for p in sys.argv[1:3])
info=plistlib.loads(app.read_bytes())
# ZIP tools may normalize accented filenames between NFC and NFD. Keep
# signed resource paths ASCII and retain the display name in the plist.
binary=info['CFBundleExecutable']
(app.parent/'MacOS'/binary).rename(app.parent/'MacOS'/'Rumblefield')
(app.parent/'Resources'/(binary+'.pck')).rename(app.parent/'Resources'/'Rumblefield.pck')
info.pop('LSMinimumSystemVersionByArchitecture',None)
info.update(LSMinimumSystemVersion='13.0',CFBundleExecutable='Rumblefield',CFBundleShortVersionString=sys.argv[4],RumblefieldSource=sys.argv[3])
app.write_bytes(plistlib.dumps(info))
helper.write_bytes(plistlib.dumps(dict(
    CFBundleExecutable='Adventure',CFBundleIdentifier=info['CFBundleIdentifier']+'.adventure',
    CFBundleName='潮汐镇',CFBundlePackageType='APPL',CFBundleIconFile='icon.icns',
    CFBundleURLTypes=[dict(CFBundleURLName=info['CFBundleIdentifier']+'.adventure',
                           CFBundleURLSchemes=['rumblefield-adventure'])],
    CFBundleShortVersionString=info['CFBundleShortVersionString'],CFBundleVersion=info['CFBundleVersion'],
    LSMinimumSystemVersion='12.0',AdventureSite=sys.argv[5],NSHighResolutionCapable=True)))
PY
codesign --force --sign - --timestamp=none "$helper"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=4 "$app"
dest="$out/$app_version-$rev-$(date +%Y%m%d-%H%M%S)"
mkdir "$dest"
mv "$app" "$dest/"
ditto -c -k --sequesterRsrc --keepParent "$dest/Pokémon Rumblefield.app" "$dest/Rumblefield-macOS-universal.zip"
echo "$dest"
