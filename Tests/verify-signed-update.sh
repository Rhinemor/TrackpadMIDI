#!/bin/bash
# Confirm that two releases have different code hashes but share their code requirement.
# Does not change permissions or submit any HID commands.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base="$tmp/current/Trackpad MIDI.app"
update="$tmp/next/Trackpad MIDI.app"
mkdir "$tmp/current" "$tmp/next"
ditto --noextattr --norsrc "../Trackpad MIDI.app" "$base"
codesign --verify --strict "$base"
ditto --noextattr --norsrc "$base" "$update"
version=$(plutil -extract CFBundleVersion raw "$update/Contents/Info.plist")
plutil -replace CFBundleVersion -string "$version.1" "$update/Contents/Info.plist"
bash ../Source/sign-local.sh "$update"
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'; }
code_hash() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
req=$(requirement "$base")
[[ "$req" == *"certificate leaf"* && "$req" == "$(requirement "$update")" ]]
[[ -n "$(code_hash "$base")" && "$(code_hash "$base")" != "$(code_hash "$update")" ]]
codesign --verify --strict -R "=$req" "$update"
echo 'PASS: different CDHashes, matching certificate + application identifier'
