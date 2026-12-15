#!/bin/bash
# Keep one machine-local code identity across rebuilds. No system trust changes.
set -euo pipefail
umask 077
app="${1:?expected the built .app path}"
home="$HOME/Library/Application Support/TrackpadMIDI/Signing"
name="Trackpad MIDI Local Signing"
kc="$home/trackpad.keychain-db"
mkdir -p "$home"
chmod 700 "$home"
tmp=$(mktemp -d)
cleanup() {
    if [[ -f "$kc" ]]; then /usr/bin/security lock-keychain "$kc" >/dev/null 2>&1 || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
if [[ ! -e "$kc" ]]; then
    # Keep the new keychain out of the system's search list. Import only
    # this app's non-exportable signing key. Never export it in a release.
    if [[ -e "$home/identity" ]]; then
        echo "Local signing keychain missing. Restore $kc before rebuilding." >&2
        exit 1
    fi
    cat > "$tmp/cert.conf" <<CONF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$name
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
subjectKeyIdentifier=hash
CONF
    /usr/bin/openssl req -new -x509 -newkey rsa:3072 -nodes -days 3650 -config "$tmp/cert.conf" \
        -out "$tmp/public.crt" -keyout "$tmp/private.key" 2>"$tmp/generate.log" || { cat "$tmp/generate.log" >&2; exit 1; }
    token=$(/usr/bin/openssl rand -hex 32)
    /usr/bin/openssl pkcs12 -export -out "$tmp/import.p12" -inkey "$tmp/private.key" \
        -in "$tmp/public.crt" -passout stdin <<<"$token"
    cat > "$tmp/create.swift" <<'SWIFT'
import Security
import Foundation
var kc: SecKeychain?
let password = readLine()!
let status = SecKeychainCreate(CommandLine.arguments[1], UInt32(password.utf8.count), password, false, nil, &kc)
guard status == errSecSuccess else { fatalError("Keychain creation failed: \(status)") }
SWIFT
    /usr/bin/openssl rand -hex 32 > "$home/unlock"
    password=$(cat "$home/unlock")
    /usr/bin/xcrun swift -suppress-warnings "$tmp/create.swift" "$kc" <<<"$password"
    /usr/bin/security import "$tmp/import.p12" -k "$kc" -P "$token" -x -T /usr/bin/codesign
    /usr/bin/security set-key-partition-list -S apple-tool: -k "$password" "$kc" >/dev/null
    /usr/bin/openssl x509 -in "$tmp/public.crt" -fingerprint -sha1 -noout | cut -d= -f2 | tr -d ':' > "$home/identity"
fi
identity=$(cat "$home/identity")
[[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || exit 1
/usr/bin/security unlock-keychain -p "$(cat "$home/unlock")" "$kc"
/usr/bin/codesign --force --keychain "$kc" --timestamp=none --options runtime --sign "$identity" "$app"
/usr/bin/codesign --verify --strict -R "=identifier \"io.trackpadmidi.player.mac\" and certificate leaf = H\"$identity\"" "$app"
