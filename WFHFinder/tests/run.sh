#!/bin/bash
# Builds and runs the Cover Flow layout tests (stand-in Finder views, real
# AppKit). Nothing is loaded into the running Finder.
set -e
cd "$(dirname "$0")/.."
mkdir -p build
xcrun clang -arch x86_64 -mmacosx-version-min=10.9 \
    -Wall -Wno-deprecated-declarations -fno-objc-arc -stdlib=libc++ -I../ZKSwizzle \
    -framework Cocoa -lc++ \
    -o build/CoverFlowTests tests/CoverFlowTests.mm ../ZKSwizzle/ZKSwizzle.m
./build/CoverFlowTests
