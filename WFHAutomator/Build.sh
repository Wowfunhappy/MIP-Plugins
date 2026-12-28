#!/bin/bash
# Builds build/WFHAutomator.bundle (x86_64: Automator and Automator Launcher
# are 64-bit only, so there is no other slice to build for).
# To install, copy the bundle into /usr/share/mip/Bundles/, reopen Automator and
# quit Automator Launcher (killall "Automator Launcher"); the next workflow
# starts the Launcher again with the plugin loaded.
set -e
cd "$(dirname "$0")"

NAME=WFHAutomator
BUNDLE="build/$NAME.bundle"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

clang -dynamiclib -arch x86_64 -mmacosx-version-min=10.6 -Wall -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" WFHAutomator.m LauncherFix.m ResultsFix.m

echo "Built $BUNDLE"
