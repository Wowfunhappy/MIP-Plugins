#!/bin/bash
# Builds build/NoBluetoothLowBatteryWarnings.bundle (x86_64: both Mavericks
# hosts are 64-bit and do not use garbage collection).
# To install, copy the bundle into /usr/share/mip/Bundles/ and log out/in.
set -e
cd "$(dirname "$0")"

NAME=NoBluetoothLowBatteryWarnings
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

clang -bundle -arch x86_64 -mmacosx-version-min=10.9 \
    -Os -Wall -Wextra -fno-objc-arc -framework Foundation \
    -o "$BUNDLE/Contents/MacOS/$NAME" NoBluetoothLowBatteryWarnings.m

echo "Built $BUNDLE"
