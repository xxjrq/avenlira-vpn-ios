#!/usr/bin/env bash
set -euo pipefail

app="${1:?Pass the path to the unsigned Avenlira iOS app}"
extension="$app/PlugIns/PacketTunnel.appex/Info.plist"
openssl="$app/Frameworks/openssl.framework/openssl"

[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == com.avenlira.network.vpn ]]
[[ $(plutil -extract CFBundleIdentifier raw "$extension") == com.avenlira.network.vpn.PacketTunnel ]]

if ! plutil -extract CFBundleDisplayName raw "$extension" >/dev/null 2>&1; then
  plutil -insert CFBundleDisplayName -string 'Avenlira VPN Tunnel' "$extension"
fi

# OpenSSL-Apple 3.2.108 includes an arm64e slice built with iOS SDK 17.2.
# The release app and the packet tunnel are arm64. Keep that device slice.
architectures=$(xcrun lipo -archs "$openssl")
case "$architectures" in
  arm64) ;;
  'arm64 arm64e'|'arm64e arm64')
    output=$(mktemp "$openssl.XXXXXXXX")
    trap 'rm "$output"' EXIT
    xcrun lipo "$openssl" -thin arm64 -output "$output"
    chmod 755 "$output"
    mv "$output" "$openssl"
    trap - EXIT
    ;;
  *) printf 'Unexpected OpenSSL device architectures: %s\n' "$architectures" >&2; exit 1 ;;
esac
