#!/bin/bash
# Tests the plugin: its logic against a stand-in HAL, with and without garbage
# collection; its import rebinding against the installed SystemUIServer,
# BezelServices, Sound preferences and StandardAdditions; and the built bundle
# inside stand-ins for loginwindow, System Preferences and other apps, driving
# their own volume code, and every CoreAudio call an app can make for a
# volume, against a private aggregate of two built-in outputs. Those outputs'
# volumes and mutes are changed during the test and put back afterwards; no
# other device is touched, and the default output stays as it is.
set -e
cd "$(dirname "$0")/.."
./build.sh
CLANG=$(../tools/gc-clang.sh)
SDK=(-isysroot "$(xcrun --show-sdk-path)")
OUT=build/tests
mkdir -p "$OUT"
TEST_DOMAIN=Wowfunhappy.AggregateVolume.Tests

logic() {  # name, flags...
    local name=$1; shift
    "$CLANG" "${SDK[@]}" -mmacosx-version-min=10.9 -Wall -Wno-unused-parameter -fno-objc-arc "$@" \
        -DAV_PREFS_DOMAIN="\"$TEST_DOMAIN\"" -include tests/FakeHAL.h \
        -framework Foundation -framework CoreAudio -framework AudioToolbox \
        -o "$OUT/$name" tests/LogicTests.m AVCore.m tests/FakeHAL.c 2>&1 | grep -v 'no such sysroot' || true
    "$OUT/$name"
}
logic LogicTests -arch x86_64
logic LogicTests-i386 -arch i386
logic LogicTests-GC -arch x86_64 -fobjc-gc-only
defaults delete "$TEST_DOMAIN" > /dev/null 2>&1 || true

for arch in x86_64 i386; do
    clang -arch $arch -mmacosx-version-min=10.9 -Wall -o "$OUT/RebindTests-$arch" tests/RebindTests.c AVRebind.c
    "$OUT/RebindTests-$arch"
done

PLUGIN="$PWD/build/AggregateVolume.bundle/Contents/MacOS/AggregateVolume"
# Every change any image in a host test makes to an audio device goes through
# Guard.dylib, which refuses all but the test's own devices.
clang -dynamiclib -arch x86_64 -arch i386 -mmacosx-version-min=10.9 -Wall -Wno-unused-parameter \
    -framework CoreAudio -framework AudioToolbox -o "$OUT/Guard.dylib" tests/Guard.c
# The built-in outputs' volumes and mutes are put back on exit, however the
# host tests end.
clang -mmacosx-version-min=10.9 -Wall -framework CoreAudio -framework CoreFoundation -o "$OUT/Outputs" tests/Outputs.c
"$OUT/Outputs" save "$OUT/outputs.saved"
trap '"$OUT/Outputs" restore "$OUT/outputs.saved"' EXIT
host() {  # name, bundle identifier, flags...
    local name=$1 identifier=$2; shift 2
    /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string $identifier" "$OUT/$name.plist" > /dev/null 2>&1 ||
        /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $identifier" "$OUT/$name.plist" > /dev/null
    "$CLANG" "${SDK[@]}" -mmacosx-version-min=10.9 -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
        -fno-objc-arc "$@" -sectcreate __TEXT __info_plist "$OUT/$name.plist" \
        -framework Foundation -framework AppKit -framework CoreAudio -framework AudioToolbox \
        -o "$OUT/$name" tests/HostTests.m AVRebind.c 2>&1 | grep -v 'no such sysroot' || true
    DYLD_INSERT_LIBRARIES="$PWD/$OUT/Guard.dylib" "$OUT/$name" "$PLUGIN"
}
host HostBezel com.apple.loginwindow -arch x86_64 -DHOST_BEZEL
host HostBezelLate com.apple.loginwindow -arch x86_64 -DHOST_BEZEL -DHOST_BEZEL_LATE  # BezelServices before the plugin
host HostSound com.apple.systempreferences -arch x86_64 -fobjc-gc -DHOST_SOUND  # as System Preferences, which is GC only when 64-bit
host HostSound-i386 com.apple.systempreferences -arch i386 -DHOST_SOUND
host HostScript Wowfunhappy.AggregateVolume.ScriptTests -arch x86_64 -DHOST_SCRIPT
host HostScript-i386 Wowfunhappy.AggregateVolume.ScriptTests -arch i386 -DHOST_SCRIPT
host HostScript-GC Wowfunhappy.AggregateVolume.ScriptTests -arch x86_64 -fobjc-gc -DHOST_SCRIPT
host HostAPI Wowfunhappy.AggregateVolume.APITests -arch x86_64 -DHOST_API
host HostAPI-i386 Wowfunhappy.AggregateVolume.APITests -arch i386 -DHOST_API
host HostAPI-GC Wowfunhappy.AggregateVolume.APITests -arch x86_64 -fobjc-gc -DHOST_API
