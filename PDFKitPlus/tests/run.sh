#!/bin/bash
set -e
cd "$(dirname "$0")/.."
./build.sh

ARCHS=$(lipo -info build/PDFKitPlus.bundle/Contents/MacOS/PDFKitPlus)
case " $ARCHS " in
    *" i386 "*) ;;
    *) echo "FAIL: missing i386 slice ($ARCHS)" >&2; exit 1 ;;
esac
case " $ARCHS " in
    *" x86_64 "*) ;;
    *) echo "FAIL: missing x86_64 slice ($ARCHS)" >&2; exit 1 ;;
esac
if otool -l build/PDFKitPlus.bundle/Contents/MacOS/PDFKitPlus | grep -qi '__objc'; then
    echo "FAIL: unexpected Objective-C section in pure-C bundle" >&2
    exit 1
fi

CLANG=$(xcrun --find clang)
SDKROOT=$(xcrun --show-sdk-path 2>/dev/null || true)
SYSROOT_ARGS=()
if [ -n "$SDKROOT" ]; then
    SYSROOT_ARGS=(-isysroot "$SDKROOT")
fi
"$CLANG" -arch x86_64 -mmacosx-version-min=10.9 \
    "${SYSROOT_ARGS[@]}" \
    -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -fno-objc-arc \
    -framework Cocoa -framework Quartz \
    -o build/PDFSecurityR6Tests tests/PDFSecurityR6Tests.m

./build/PDFSecurityR6Tests baseline
if [ -f /usr/share/mip/loader.dylib ]; then
    DYLD_INSERT_LIBRARIES=/usr/share/mip/loader.dylib \
        ./build/PDFSecurityR6Tests plugin "$PWD/build/PDFKitPlus.bundle"
else
    echo "Skipping PDFKitPlus plugin check (/usr/share/mip/loader.dylib not found)."
fi
