#!/bin/bash
# Builds build/AggregateVolume.bundle (i386 + x86_64, for garbage-collected apps
# too).
# To install, copy the bundle into /usr/share/mip/Bundles/, then log out and
# back in (see README.md).
set -e
cd "$(dirname "$0")"

NAME=AggregateVolume
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

# It loads into every app, garbage-collected ones included: built for GC too
# (-fobjc-gc), with the clang that ../tools/gc-clang.sh provides.
CLANG=$(../tools/gc-clang.sh)
"$CLANG" -bundle -arch i386 -arch x86_64 -mmacosx-version-min=10.9 -isysroot "$(xcrun --show-sdk-path)" \
    -fobjc-gc -Os -Wall -Wextra -Wno-unused-parameter -fno-objc-arc \
    -framework Foundation -framework CoreAudio -framework AudioToolbox \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    AggregateVolume.m AVCore.m AVRebind.c

echo "Built $BUNDLE"
