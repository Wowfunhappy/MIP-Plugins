#!/bin/bash
# Builds build/WFHFinder.bundle (x86_64: Finder is 64-bit only and doesn't use
# garbage collection, so Xcode's clang builds it). To install, copy the bundle
# into /usr/share/mip/Bundles/ and relaunch Finder (killall Finder).
set -e
cd "$(dirname "$0")"

NAME=WFHFinder
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

xcrun clang -bundle -arch x86_64 -mmacosx-version-min=10.9 -isysroot "$(xcrun --show-sdk-path)" \
    -Os -Wall -Wno-deprecated-declarations -fno-objc-arc -stdlib=libc++ -I../ZKSwizzle \
    -framework Cocoa -lc++ \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    WFHFinder.mm ../ZKSwizzle/ZKSwizzle.m

echo "Built $BUNDLE"
