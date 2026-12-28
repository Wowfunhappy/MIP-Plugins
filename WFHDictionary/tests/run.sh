#!/bin/bash
# Off-screen tests with the real Lookup.framework, in 64-bit and 32-bit
# processes, loading it as AppKit does (NSBundle) and as WebKit does (dlopen).
# The lookup they make has no results, but Lookup still asks Wikipedia
# (lookupd) before saying so. The harness has its own copy of the plugin, and
# runs as an app with the bundle identifier that WFHDictionary's Info.plist
# excludes, so MIP leaves an installed WFHDictionary out of it.
set -e
cd "$(dirname "$0")/.."
for ARCH in x86_64 i386; do
    APP="build/WFHDictionaryTests-$ARCH.app"
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS"
    cp tests/Info.plist "$APP/Contents/Info.plist"
    xcrun clang -arch $ARCH -mmacosx-version-min=10.9 -Wall -Wno-deprecated-declarations -fno-objc-arc \
        -framework Cocoa -o "$APP/Contents/MacOS/WFHDictionaryTests" tests/WFHDictionaryTests.m
    "$APP/Contents/MacOS/WFHDictionaryTests"
    WFHDICTIONARY_TEST_DLOPEN=1 "$APP/Contents/MacOS/WFHDictionaryTests"
done
