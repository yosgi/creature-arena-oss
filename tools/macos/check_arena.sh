#!/bin/bash
# Switch between the home page and the arena in a copy of a built app, with its own identifier and save folders.
# Usage: check_arena.sh "build/macos/<build folder>/Pokémon Rumblefield.app"
set -euo pipefail
cd "$(dirname "$0")/../.."
built="$1"
qa="$(mktemp -d "$PWD/build/macos/qa-arena.XXXXXXXX")"
trap 'rm -rf "$qa"' EXIT
mkdir "$qa/home"
app="$qa/Check.app"
cp -cR "$built" "$app" 2>/dev/null || cp -R "$built" "$app"
sed -e '/^application.run()/i\
verifyArena(delegate)
' -e 's/cfg.websiteDataStore = .default()/cfg.websiteDataStore = .nonPersistent()/' tools/macos/Adventure.swift > "$qa/main.swift"
xcrun swiftc "$qa/main.swift" tools/macos/{Controllers,check_arena}.swift -o "$app/Contents/MacOS/Rumblefield"
plutil -replace CFBundleIdentifier -string org.creaturearena.rumblefield.check "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
HOME="$qa/home" CFFIXED_USER_HOME="$qa/home" "$app/Contents/MacOS/Rumblefield" 2>"$qa/errors.log" || { tail -20 "$qa/errors.log"; exit 1; }
sleep 1
if pgrep -f "$qa" >/dev/null; then echo "FAIL: programs left running"; pkill -f "$qa"; exit 1; fi
test -d "$qa/home/Library/Application Support/Rumblefield/Adventure"
echo "PASS: the app ends with the arena and leaves nothing running"
