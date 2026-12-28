#!/bin/bash
set -e
cd "$(dirname "$0")/.."
mkdir -p build
for test in QuickTimeGlyphTests TitleBarArtTests; do
    clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wno-deprecated-declarations -fno-objc-arc \
        -I../ZKSwizzle -framework Cocoa -framework ApplicationServices \
        -o build/$test tests/$test.m ../ZKSwizzle/ZKSwizzle.m
done
art=("/Applications/QuickTime Player.app/Contents/Resources")
snow="/usr/share/mip/Bundles/SnowLeopardWindows.bundle/Contents/Resources/SLQuickTimeArt"
if [ -d "$snow" ]; then art+=("$snow"); fi
build/QuickTimeGlyphTests "$PWD/Resources" "${art[@]}"
# In Blue and in Graphite: a copy of the test with a name of its own has
# Graphite in its own preferences, which are removed afterwards.
cp build/TitleBarArtTests build/TitleBarArtTestsGraphite
trap 'defaults delete TitleBarArtTestsGraphite 2> /dev/null; rm -f ~/Library/Preferences/TitleBarArtTestsGraphite.plist' EXIT
defaults write TitleBarArtTestsGraphite AppleAquaColorVariant -int 6
for test in TitleBarArtTests TitleBarArtTestsGraphite; do
    build/$test "$PWD/Resources"
    if [ -d /usr/share/mip/Bundles/SnowLeopardWindows.bundle ]; then
        build/$test "$PWD/Resources" --check-in
    fi
done
