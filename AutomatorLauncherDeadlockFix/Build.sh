#!/bin/bash
# Builds build/AutomatorLauncherDeadlockFix.bundle (x86_64: Automator Launcher
# is 64-bit only, so there is no other slice to build for).
# To install, copy the bundle into /usr/share/mip/Bundles/ and quit Automator
# Launcher (killall "Automator Launcher"); the next workflow starts it again
# with the plugin loaded.
set -e
cd "$(dirname "$0")"

NAME=AutomatorLauncherDeadlockFix
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

clang -dynamiclib -arch x86_64 -mmacosx-version-min=10.6 -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" "$NAME.m"

echo "Built $BUNDLE"
