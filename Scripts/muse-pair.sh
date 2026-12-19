#!/usr/bin/env bash
# Compiles and runs the one-time macOS BLE pairing helper for Adv Pilot <-> Muse app.
# Usage: bash Scripts/muse-pair.sh --token-file <path-to-sdk-token> [--out Config/muse-pairing.json]
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
cat > "$out/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>gg.neighbor.advpilot.musepair</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Adv Pilot を Muse アプリと BLE ペアリングするために Bluetooth を使います。</string>
</dict></plist>
EOF
swiftc -parse-as-library -framework AppKit -framework CoreBluetooth -framework CryptoKit -framework Foundation \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$out/Info.plist" \
    Sources/Core/MusePairing.swift Scripts/muse-pair.swift -o "$out/muse-pair"
exec "$out/muse-pair" "$@"
