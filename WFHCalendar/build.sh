#!/bin/bash
# Builds only. Copy the bundle to MIP's Bundles directory and relaunch Calendar.
set -e
cd "$(dirname "$0")"

NAME=WFHCalendar
BUNDLE="build/$NAME.bundle"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

SDK_ARGS=()
SDK_PATH="$(xcrun --show-sdk-path)"
if [ -n "$SDK_PATH" ]; then SDK_ARGS=(-isysroot "$SDK_PATH"); fi
xcrun clang -bundle -arch x86_64 -mmacosx-version-min=10.9 \
    "${SDK_ARGS[@]}" -Os -Wall -Wextra -Wno-unused-parameter \
    -Wno-deprecated-declarations -fno-objc-arc -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" WFHCalendar.m
echo "Built $BUNDLE"
