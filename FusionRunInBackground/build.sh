#!/bin/bash
# Builds build/FusionRunInBackground.bundle (x86_64, like Fusion itself).
# To install, copy the bundle into /usr/share/mip/Bundles/ and relaunch
# VMware Fusion.
set -e
cd "$(dirname "$0")"

NAME=FusionRunInBackground
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
cp -R Resources "$BUNDLE/Contents/Resources"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

clang -bundle -arch x86_64 -mmacosx-version-min=10.9 \
    -Os -Wall -Wno-deprecated-declarations -fno-objc-arc -I../ZKSwizzle \
    -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    FusionRunInBackground.m ../ZKSwizzle/ZKSwizzle.m

echo "Built $BUNDLE"
