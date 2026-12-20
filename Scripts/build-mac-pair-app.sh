#!/usr/bin/env bash
# Builds a double-clickable macOS app bundle (build/MuseDive Pair.app) and
# release archive (build/MuseDive-Pair-macOS.zip) from Sources/Core/MusePairing.swift
# and MacPairApp/MuseDivePairApp.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

app_dir="build/MuseDive Pair.app"
contents="$app_dir/Contents"
macos="$contents/MacOS"
resources="$contents/Resources"

rm -rf "$app_dir" build/MuseDive-Pair-macOS.zip
mkdir -p "$macos" "$resources"

swiftc -O -parse-as-library \
    -target arm64-apple-macosx13.0 \
    Sources/Core/MusePairing.swift \
    MacPairApp/MuseDivePairApp.swift \
    -o "$macos/MuseDivePair"

cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ja</string>
    <key>CFBundleDisplayName</key>
    <string>MuseDive Pair</string>
    <key>CFBundleExecutable</key>
    <string>MuseDivePair</string>
    <key>CFBundleIdentifier</key>
    <string>com.neighbor.musedive.pair</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MuseDive Pair</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>MuseDive Pair advertises MG-mac over Bluetooth LE so the official Muse app on your iPhone can complete one-time pairing.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$app_dir"
ditto -c -k --sequesterRsrc --keepParent "$app_dir" build/MuseDive-Pair-macOS.zip
echo "Built: $app_dir"
echo "Archive: build/MuseDive-Pair-macOS.zip"
