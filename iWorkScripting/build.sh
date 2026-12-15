#!/bin/bash
# Builds build/iWorkScripting.bundle (x86_64: iWork is 64-bit only) and
# build/iWork Scripting.scptd.
# To install, copy the bundle into /usr/share/mip/Bundles/ and the script
# library into /Library/Script Libraries/, then relaunch the iWork apps.
set -e
cd "$(dirname "$0")"

NAME=iWorkScripting
LIBRARY="iWork Scripting"
BUNDLE="build/$NAME.bundle"

rm -rf build
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp Info.plist "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y.%m.%d)" "$BUNDLE/Contents/Info.plist" > /dev/null
chmod 644 "$BUNDLE/Contents/Info.plist"

FLAGS="-arch x86_64 -mmacosx-version-min=10.9 -Os -Wall -Wno-deprecated-declarations -I../ZKSwizzle"

# ZKSwizzle doesn't use ARC; the plugin does.
clang $FLAGS -fno-objc-arc -c -o build/ZKSwizzle.o ../ZKSwizzle/ZKSwizzle.m
clang -bundle $FLAGS -fobjc-arc \
    -framework Cocoa \
    -o "$BUNDLE/Contents/MacOS/$NAME" \
    *.m build/ZKSwizzle.o
rm build/ZKSwizzle.o

# Each app loads its own terminology, from a bundle of its own inside this one.
for APP in Pages Keynote Numbers; do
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

# Scripts get the terminology from a script library: use script "iWork Scripting"
SCPTD="build/$LIBRARY.scptd"
osacompile -o "$SCPTD" "Library/$LIBRARY.applescript"
xmllint --xinclude --nonet Terminology/Library.sdef > "$SCPTD/Contents/Resources/$LIBRARY.sdef"
cat > "$SCPTD/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>Wowfunhappy.$NAME.Library</string>
	<key>CFBundleName</key>
	<string>$LIBRARY</string>
	<key>CFBundleShortVersionString</key>
	<string>$(date +%Y.%m.%d)</string>
	<key>OSAScriptingDefinition</key>
	<string>$LIBRARY.sdef</string>
</dict>
</plist>
PLIST

echo "Built $BUNDLE and $SCPTD"
