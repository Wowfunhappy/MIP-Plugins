#!/bin/bash
# Builds build/iWorkScripting.bundle. It holds two binaries: iWorkScripting,
# for every app (i386 + x86_64), and iWorkCommands, for Pages, Keynote and
# Numbers (x86_64: iWork is 64-bit only).
# To install, copy the bundle into /usr/share/mip/Bundles/, then relaunch the
# iWork apps and any app that compiles scripts.
set -e
cd "$(dirname "$0")"

NAME=iWorkScripting
BUNDLE="build/$NAME.bundle"

rm -rf build
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp Info.plist "$BUNDLE/Contents/Info.plist"
chmod 644 "$BUNDLE/Contents/Info.plist"

# C, and no frameworks but CoreFoundation, since every app loads it.
clang -bundle -arch i386 -arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -Wextra -Wno-unused-parameter \
    -Wno-deprecated-declarations -I../AggregateVolume -framework CoreFoundation \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    Dictionary.c ../AggregateVolume/AVRebind.c

# ZKSwizzle doesn't use ARC; the plugin does.
FLAGS="-arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -Wno-deprecated-declarations -I../ZKSwizzle"
clang $FLAGS -fno-objc-arc -c -o build/ZKSwizzle.o ../ZKSwizzle/ZKSwizzle.m
clang -bundle $FLAGS -fobjc-arc \
    -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/iWorkCommands" \
    *.m build/ZKSwizzle.o
rm build/ZKSwizzle.o

for APP in Pages Keynote Numbers; do
    # The app loads its additions from a bundle of its own inside this one.
    # The apps that compile scripts read them from there as well.
    SUB="$BUNDLE/Contents/Resources/$APP.bundle/Contents"
    mkdir -p "$SUB/Resources"
    xmllint --xinclude --nonet Terminology/$APP.sdef > "$SUB/Resources/$APP.sdef"
    cat > "$SUB/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>Wowfunhappy.$NAME.$APP</string>
	<key>CFBundlePackageType</key>
	<string>BNDL</string>
	<key>OSAScriptingDefinition</key>
	<string>$APP.sdef</string>
</dict>
</plist>
PLIST
done

echo "Built $BUNDLE"
