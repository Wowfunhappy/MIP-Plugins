#!/bin/bash
# Builds build/PDFKitPlus.bundle (i386 + x86_64).
# Pure C with no Objective-C runtime metadata, so it is safe to load into
# garbage-collected apps as well. The R=6 CoreGraphics hooks are x86_64 only.
# To install, copy the bundle into /usr/share/mip/Bundles/ and relaunch your
# apps (including Finder for Quick Look).
set -e
cd "$(dirname "$0")"

NAME=PDFKitPlus
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

# Use Xcode/CLT clang so both i386 and x86_64 slices build reliably.
CLANG=$(xcrun --find clang)
SDKROOT=$(xcrun --show-sdk-path 2>/dev/null || true)
SYSROOT_ARGS=()
if [ -n "$SDKROOT" ]; then
    SYSROOT_ARGS=(-isysroot "$SDKROOT")
fi
"$CLANG" -bundle -arch i386 -arch x86_64 -mmacosx-version-min=10.9 \
    "${SYSROOT_ARGS[@]}" \
    -Os -Wall -Wextra \
    -framework CoreFoundation -framework CoreGraphics \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    PDFSecurityR6.c

echo "Built $BUNDLE"
