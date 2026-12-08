#!/bin/bash
set -e
cd "$(dirname "$0")/.."
mkdir -p build
clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wno-deprecated-declarations -fno-objc-arc \
    -I../ZKSwizzle -framework Cocoa -framework ApplicationServices \
    -o build/QuickTimeGlyphTests tests/QuickTimeGlyphTests.m ../ZKSwizzle/ZKSwizzle.m
art=("/Applications/QuickTime Player.app/Contents/Resources")
snow="/usr/share/mip/Bundles/SnowLeopardWindows.bundle/Contents/Resources/SLQuickTimeArt"
if [ -d "$snow" ]; then art+=("$snow"); fi
build/QuickTimeGlyphTests "$PWD/Resources" "${art[@]}"
