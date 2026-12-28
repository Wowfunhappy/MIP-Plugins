#!/bin/bash
set -e
cd "$(dirname "$0")/.."
mkdir -p build
xcrun clang -arch x86_64 -mmacosx-version-min=10.9 \
    -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations \
    -fno-objc-arc -framework Cocoa -framework Automator -framework Quartz \
    -o build/RuntimeTests tests/RuntimeTests.m ResultsFix.m
./build/RuntimeTests
