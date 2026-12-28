#!/bin/bash
# Tests the built plugin: its logic, against stand-in classes; then its hooks,
# against the installed Fusion's executable. Fusion itself doesn't launch, and
# a Fusion that is already running isn't affected.
set -e
cd "$(dirname "$0")/.."
./build.sh
PLUGIN="$PWD/build/FusionRunInBackground.bundle/Contents/MacOS/FusionRunInBackground"
FUSION="/Applications/VMware Fusion.app/Contents/MacOS/VMware Fusion"

clang -arch x86_64 -mmacosx-version-min=10.9 -Wall -Wno-deprecated-declarations -fno-objc-arc \
    -framework Cocoa -framework Carbon -o build/LogicTests tests/LogicTests.m
build/LogicTests "$PLUGIN" -AppleLanguages '(en)'

clang -dynamiclib -arch x86_64 -mmacosx-version-min=10.9 -Wall -fno-objc-arc \
    -framework Foundation -o build/FusionCheck.dylib tests/FusionCheck.m
PLUGIN="$PLUGIN" DYLD_INSERT_LIBRARIES="$PWD/build/FusionCheck.dylib" "$FUSION"
