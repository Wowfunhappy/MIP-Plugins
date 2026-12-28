#!/bin/bash
# Builds build/WFHDictionary.bundle (i386 + x86_64, for garbage-collected apps
# too). To install, copy the bundle into /usr/share/mip/Bundles/ and relaunch
# your apps.
set -e
cd "$(dirname "$0")"

NAME=WFHDictionary
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

# It loads into every app, garbage-collected ones included: built for GC too
# (-fobjc-gc), with the clang that ../tools/gc-clang.sh provides.
CLANG=$(../tools/gc-clang.sh)
SDK_ARGS=()
SDK_PATH="$(xcrun --show-sdk-path 2>/dev/null || true)"
if [ -n "$SDK_PATH" ]; then SDK_ARGS=(-isysroot "$SDK_PATH"); fi
"$CLANG" -bundle -arch i386 -arch x86_64 -mmacosx-version-min=10.9 "${SDK_ARGS[@]}" \
    -fobjc-gc -Os -Wall -Wno-deprecated-declarations -fno-objc-arc \
    -framework Cocoa -framework CoreServices \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    WFHDictionary.m

echo "Built $BUNDLE"
