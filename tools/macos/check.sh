#!/bin/bash
# Verify a fresh extraction and boot the release with a test-only scene driver.
set -euo pipefail
cd "$(dirname "$0")/../.."
test -f "$1"
shots="$(mktemp -d "$PWD/build/macos/verify.XXXXXXXX")"
echo "$shots"
ditto -x -k "$1" "$shots"
app="$shots/Pokémon Rumblefield.app"
codesign --verify --deep --strict --verbose=2 "$app"
arena="$app/Contents/Helpers/Arena.app/Contents"
licences="$app/Contents/Resources/Licences"
test -s "$licences/sprite-licence.txt"
test -n "${ALLOW_STAND_INS:-}" || grep -q CHUNSOFT "$licences/sprite-credits.txt"
grep -q "OpenSSL License" "$licences/python-libraries.txt"
grep -q "Godot Engine" "$licences/godot.txt"
for bin in "$app/Contents/MacOS/Rumblefield" "$arena/MacOS/Arena"; do
    lipo "$bin" -verify_arch arm64 x86_64
done
export RUMBLEFIELD_SHOTS="$shots"
# From here on every program saves into an empty home folder, not into the player's.
# Godot finds no user:// in a path with "//", and TMPDIR ends with a slash.
tmp="${TMPDIR:-/tmp}"
home="$(mktemp -d "${tmp%/}/rumblefield-check.XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home"
"$arena/MacOS/Arena" --audio-driver Dummy --quit-after 10 --log-file "$shots/launch.log"
# Release binaries do not execute external scripts. Inspect the exact same
# shipped PCK with the matching editor after booting the actual app above.
godot --audio-driver Dummy --main-pack "$arena/Resources/Arena.pck" --script "$PWD/tools/macos/smoke.gd" --quit-after 600 --log-file "$shots/training.log"
test -s "$shots/training.png"
code=0
godot --audio-driver Dummy --main-pack "$arena/Resources/Arena.pck" --script "$PWD/tools/macos/check_pad.gd" --quit-after 6000 --log-file "$shots/pad.log" -- --home-pid=$$ || code=$?
test "$code" -eq 10 || { echo "Gamepad check or Back to Home failed: $code" >&2; exit 1; }
grep -q "PASS back to battle" "$shots/pad.log"
# A sound still playing when the program quits is reported as a resource in use. That is harmless.
if grep -E '^(SCRIPT )?ERROR:' "$shots/launch.log" "$shots/training.log" "$shots/pad.log" | grep -v 'resources still in use at exit'; then exit 1; fi
