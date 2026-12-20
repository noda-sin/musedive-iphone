#!/usr/bin/env bash
# Builds a universal (arm64 + x86_64) macOS app bundle (build/MuseDive Pair.app),
# signs it with Developer ID Application (or ad-hoc if SIGN_IDENTITY=-),
# optionally notarizes + staples it via NOTARY_PROFILE, and creates build/MuseDive-Pair-macOS.zip.
set -euo pipefail
cd "$(dirname "$0")/.."

app_dir="build/MuseDive Pair.app"
contents="$app_dir/Contents"
macos="$contents/MacOS"
resources="$contents/Resources"
zip_path="build/MuseDive-Pair-macOS.zip"

sign_identity="${SIGN_IDENTITY:-Developer ID Application: NEIGHBOR CO., LTD. (7G7K93K479)}"
notary_profile="${NOTARY_PROFILE:-museearth-notary}"

rm -rf "$app_dir" "$zip_path" build/MuseDivePair-arm64 build/MuseDivePair-x86_64
mkdir -p "$macos" "$resources"

swiftc -O -parse-as-library \
    -target arm64-apple-macosx13.0 \
    Sources/Core/MusePairing.swift \
    MacPairApp/MuseDivePairApp.swift \
    -o build/MuseDivePair-arm64

swiftc -O -parse-as-library \
    -target x86_64-apple-macosx13.0 \
    Sources/Core/MusePairing.swift \
    MacPairApp/MuseDivePairApp.swift \
    -o build/MuseDivePair-x86_64

lipo -create build/MuseDivePair-arm64 build/MuseDivePair-x86_64 -output "$macos/MuseDivePair"
rm -f build/MuseDivePair-arm64 build/MuseDivePair-x86_64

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
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>MuseDive Pair advertises MG-mac over Bluetooth LE so the official Muse app on your iPhone can complete one-time pairing.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

if [ "$sign_identity" = "-" ]; then
    codesign --force --deep --sign - "$app_dir"
    ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$zip_path"
else
    codesign --force --deep --options runtime --timestamp --sign "$sign_identity" "$app_dir"
    codesign --verify --deep --strict --verbose=2 "$app_dir"
    ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$zip_path"
    if [ -n "$notary_profile" ]; then
        xcrun notarytool submit "$zip_path" --keychain-profile "$notary_profile" --wait
        xcrun stapler staple "$app_dir"
        xcrun stapler validate "$app_dir"
        rm -f "$zip_path"
        ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$zip_path"
        spctl --assess --type exec --verbose=4 "$app_dir"
    fi
fi

echo "Built: $app_dir"
echo "Archive: $zip_path"
