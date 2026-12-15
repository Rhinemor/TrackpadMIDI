#!/bin/bash
set -euo pipefail

src="$(cd "$(dirname "$0")" && pwd)"
destination="${1:-"$src/../Trackpad MIDI.app"}"
cache="$(mktemp -d "${TMPDIR:-/tmp}/trackpad-midi-build.XXXXXXXX")"
trap 'rm -rf "$cache"' EXIT
app="$cache/Trackpad MIDI.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

iconset="$cache/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$src/AppIcon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina_size=$((size * 2))
    sips -z "$retina_size" "$retina_size" "$src/AppIcon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

xcrun clang -target arm64-apple-macosx13.0 -O2 -c "$src/Steam.c" -o "$cache/Steam.o"
xcrun swiftc -import-objc-header "$src/Steam.h" "$src/Steam.swift" "$cache/Steam.o" -framework IOKit -O -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$cache}" -target arm64-apple-macosx13.0 \
    "$src"/App.swift "$src"/MIDI.swift "$src"/Playback.swift "$src"/Trackpad.swift "$src"/WaterfallView.swift \
    -o "$app/Contents/MacOS/TrackpadMIDI"
chmod 755 "$app/Contents/MacOS/TrackpadMIDI"
cp "$src/Info.plist" "$app/Contents/Info.plist"
cp "$src"/Trackpad-Demo.mid "$src"/LICENSE-nospeaker.txt "$app/Contents/Resources/"
# Sign away from File Provider metadata. Never silently fall back to ad hoc signing.
bash "$src/sign-local.sh" "$app"
mkdir -p "$(dirname "$destination")"
ditto --noextattr --norsrc "$app" "$destination"
xattr -dr com.apple.FinderInfo "$destination" 2>/dev/null || true
codesign --verify --strict "$destination"
